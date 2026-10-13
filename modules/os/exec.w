// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// popen/pclose/fileno/read from libc, used on Unix targets.
fn c_popen(cmd &char, mode &char) &void $foreign libc 'popen'

fn c_pclose(stream &void) int $foreign libc 'pclose'

fn c_fileno(stream &void) int $foreign libc 'fileno'

fn c_read(fd int, buf &void, count usize) isize $foreign libc 'read'

// Windows C runtime equivalents (msvcrt), used on Windows targets.
fn _wpopen(cmd &u16, mode &u16) &void $foreign crt

fn _pclose(stream &void) int $foreign crt

fn _fileno(stream &void) int $foreign crt

fn _read(fd int, buf &void, count u32) int $foreign crt

fn c_system(cmd &char) int $foreign libc 'system'

fn crt_system(cmd &char) int $foreign crt 'system'

fn c_execvp(file &char, argv &&char) int $foreign libc 'execvp'

fn crt_execvp(file &char, argv &&char) int $foreign crt '_execvp'

// Result has exit code and output of an `execute`d command
pub struct Result {
	exit_code int
	output    string
}

// system runs `cmd` via OS C libraries `system` function, stdio is inherited by the child process, and returns `cmd`'s exit code.
pub fn system(cmd string, a mem.Allocator) int {
	alloc :: __pick_allocator(a, context.@allocator)
	// TODO: W strings should always be NULL terminated - double check why we ended up neededing this...
	ccmd :: $if @os.windows { __windows_shell_cmd(cmd, alloc) } $else { cmd.clone(alloc) } // NUL terminated copy
	status := 0
	$if @os.windows {
		status = crt_system(&char(ccmd.str))
	} $else {
		status = c_system(&char(ccmd.str))
	}
	alloc.free(ccmd.str)
	$if @os.windows {
		return status
	} $else {
		// Unix `system` returns a wait status: WIFEXITED -> WEXITSTATUS
		if (status & 127) != 0 {
			return 128 + (status & 127) // terminated by signal is a shell convention :/
		}
		return (status >> 8) & 255
	}
}

// __windows_shell_cmd returns `cmd` prepared for `cmd.exe /c`, which strips the first and last `"` of a
// command starting with one, so such a command gets an extra pair of quotes around it.
fn __windows_shell_cmd(cmd string, alloc mem.Allocator) string {
	if cmd.len > 1 && cmd.str[0] == `"` && cmd.str[1] != `"` {
		return '"${cmd}"'@(alloc)
	}
	return cmd.clone(alloc)
}

// __vpopen starts `cmd` for reading and returns its C fd (`FILE *`), or `nil` on failure.
fn __vpopen(cmd string, a mem.Allocator) &void {
	$if @os.windows {
		alloc :: __pick_allocator(a, context.@allocator)
		wcmd :: __windows_shell_cmd(cmd, alloc)
		f :: _wpopen(wcmd.to_wide(allocator: a), 'rb'.to_wide(allocator: a))
		alloc.free(wcmd.str)
		return f
	} $else {
		return c_popen(&char(cmd.str), c'r')
	}
}

// __vfileno returns the file descriptor of `f`
fn __vfileno(f &void) int {
	$if @os.windows {
		return _fileno(f)
	} $else {
		return c_fileno(f)
	}
}

// __vread reads up to `count` bytes from descriptor `fd` into `buf`.
// It returns the number of bytes read, `0` at end of input, or a negative value on error.
fn __vread(fd int, buf &void, count int) int {
	$if @os.windows {
		return _read(fd, buf, u32(count))
	} $else {
		return int(c_read(fd, buf, usize(count)))
	}
}

// __vpclose closes `f` and returns the executed command's exit code
fn __vpclose(f &void) int {
	$if @os.windows {
		return _pclose(f)
	} $else {
		return __wait_exit_code(c_pclose(f))
	}
}

// TODO: needs header parsing...
// POSIX `wait` status field masks. C `<sys/wait.h>`
c_wait_signal_mask :: 0x7f // low 7 bits: terminating signal (`WTERMSIG`)
c_wait_exit_mask :: 0xff00 // bits 8..15: exit status (`WEXITSTATUS`)
c_wait_exit_shift :: 8

// __wait_exit_code decodes a POSIX `wait` status into an exit code.
// * A normal exited process = `WEXITSTATUS`
// * A signal = `WTERMSIG`
fn __wait_exit_code(status int) int {
	if (status & c_wait_signal_mask) == 0 {
		return (status & c_wait_exit_mask) >> c_wait_exit_shift
	}
	return status & c_wait_signal_mask
}

// __exec_cmd_rejected returns `true` for a `cmd` that is considered "unsafe" on the current platform.
fn __exec_cmd_rejected(cmd string) bool {
	$if @os.windows {
		return cmd.contains_u8(`;`) || cmd.contains_u8(u8(10))
	} $else {
		return false
	}
}

// __exec_prepare_cmd returns `cmd` wrapped so stderr and stdout is merged
fn __exec_prepare_cmd(cmd string, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	$if @os.windows {
		return join(cmd, ' 2>&1', alloc)
	} $else {
		return join('exec 2>&1;', cmd, alloc)
	}
}

// __bytes_to_string returns a NUL-terminated W `string` copy of `b` (allocated via `a`).
fn __bytes_to_string(b []u8, a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	result := alloc.alloc(u64(b.len + 1))
	if b.len > 0 {
		mem.memcpy(result, b.data, isize(b.len))
	}
	result[b.len] = 0
	return string{
		str: result
		len: u32(b.len)
	}
}

// execute starts `cmd`, waits for it to complete, and returns its exit code and output.
// stdout and stderr is merged into `Result.output` (allocated via `a`).
pub fn execute(cmd string, a mem.Allocator) Result {
	alloc :: __pick_allocator(a, context.@allocator)
	if __exec_cmd_rejected(cmd) {
		return Result{
			exit_code: -1
			output:    ';, and \\n are not allowed in shell commands'
		}
	}
	pcmd :: __exec_prepare_cmd(cmd, alloc)
	f :: __vpopen(pcmd)
	alloc.free(pcmd.str)
	if f == nil {
		return Result{
			exit_code: -1
			output:    'exec failed: ${posix_get_error_msg(*errno_ptr(), alloc)}'@(alloc)
		}
	}
	fd :: __vfileno(f)
	out := []u8{cap: 1024, @allocator: alloc}
	buf :: alloc.alloc(4096)
	pbuf :: &u8(buf)
	for {
		n :: __vread(fd, buf, 4096)
		if n <= 0 {
			break
		}
		i := 0
		for i < n {
			out << pbuf[i]
			i = i + 1
		}
	}
	alloc.free(buf)
	exit_code :: __vpclose(f)
	output :: __bytes_to_string(out, alloc)
	out.free()
	return Result{
		exit_code: exit_code
		output:    output
	}
}

// execvp replaces the current process with `cmdpath` run with the arguments `cmdargs`, `cmdpath` is looked up in
// `PATH` if it has no path separator. It only returns if the process can not be replaced.
pub fn execvp(cmdpath string, cmdargs []string, a mem.Allocator) ! {
	alloc :: __pick_allocator(a, context.@allocator)
	cargs := []&char{cap: cmdargs.len + 2, @allocator: alloc}
	cpath := cmdpath.clone(alloc) // NUL terminated copy
	cargs << &char(cpath.str)
	for _, arg in cmdargs {
		carg := arg.clone(alloc)
		cargs << &char(carg.str)
	}
	cargs << &char(nil)
	res := 0
	$if @os.windows {
		res = crt_execvp(&char(cpath.str), &&char(cargs.data))
	} $else {
		res = c_execvp(&char(cpath.str), &&char(cargs.data))
	}
	if res == -1 {
		return error(posix_get_error_msg(*errno_ptr(), alloc))
	}
	// `_execvp` on Windows returns the exit code of the child
	exit(res)
}
