// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import strings
$import time

// libpthread has `pthread_sigmask`, glibc < 2.34 does not have it in libc
libpthread :: $system_library 'libpthread'
$if @os.android {
	// bionic has it in libc and no `libpthread`
	$c libpthread {
		#include <signal.h>
	}
} $else {
	$c libpthread {
		#include <signal.h>
		$flag .ld -lpthread
	}
}

fn c_setpgid(pid i32, pgid i32) i32 $foreign libc 'setpgid'

fn c_pipe(fds &int) int $foreign libc 'pipe'

fn c_dup2(oldfd int, newfd int) int $foreign libc 'dup2'

fn c_kill(pid int, sig int) int $foreign libc 'kill'

fn c_waitpid(pid int, wstatus &int, options int) int $foreign libc 'waitpid'

$if @os.macos {
	$c libc {
		#include <spawn.h>
	}
}

$if !@os.windows {
	$c libc {
		#include <poll.h>
	}
}

fn c_posix_spawn(pid &int, path &char, file_actions &&void, attrp &&void, argv &&char, envp &&char) int $foreign libc 'posix_spawn'

fn c_posix_spawnattr_init(attr &&void) int $foreign libc 'posix_spawnattr_init'

fn c_posix_spawnattr_destroy(attr &&void) int $foreign libc 'posix_spawnattr_destroy'

fn c_posix_spawnattr_setflags(attr &&void, flags i16) int $foreign libc 'posix_spawnattr_setflags'

fn c_posix_spawnattr_setpgroup(attr &&void, pgroup int) int $foreign libc 'posix_spawnattr_setpgroup'

fn c_posix_spawnattr_setsigmask(attr &&void, mask &SigSet) int $foreign libc 'posix_spawnattr_setsigmask'

fn c_posix_spawnattr_setsigdefault(attr &&void, signals &SigSet) int $foreign libc 'posix_spawnattr_setsigdefault'

fn c_posix_spawn_file_actions_init(actions &&void) int $foreign libc 'posix_spawn_file_actions_init'

fn c_posix_spawn_file_actions_destroy(actions &&void) int $foreign libc 'posix_spawn_file_actions_destroy'

fn c_posix_spawn_file_actions_adddup2(actions &&void, fd int, new_fd int) int $foreign libc 'posix_spawn_file_actions_adddup2'

fn c_posix_spawn_file_actions_addinherit_np(actions &&void, fd int) int $foreign libc 'posix_spawn_file_actions_addinherit_np'

fn c_posix_spawn_file_actions_addchdir_np(actions &&void, path &char) int $foreign libc 'posix_spawn_file_actions_addchdir_np'

// c_spawn_file_actions_size is the size reserved for a C `posix_spawn_file_actions_t`, 80 bytes with glibc.
// c_spawn_file_actions_size :: 256

// TODO: needs a C header parser:
// C `<signal.h>` `SIGKILL`, `SIGTERM`, `SIGSTOP`, `SIGCONT` and `<sys/wait.h>` `WNOHANG`
c_sigkill :: 9
c_sigterm :: 15
c_sigstop :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd { 17 } $else { 19 }
c_sigcont :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd { 19 } $else { 18 }
c_wnohang :: 1
c_sigpipe :: 13 // `SIGPIPE`
c_sig_block :: $if @os.linux || @os.android { 0 } $else { 1 } // `SIG_BLOCK` of `pthread_sigmask`
c_sig_setmask :: $if @os.linux || @os.android { 2 } $else { 3 } // `SIG_SETMASK` of `pthread_sigmask`
c_epipe :: 32 // `EPIPE`
c_spawn_eagain :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd { 35 } $else { 11 } // `EAGAIN`
c_f_getfl_nix :: 3 // `F_GETFL`
c_o_nonblock_nix :: $if @os.macos || @os.ios || @os.freebsd || @os.openbsd { 4 } $else { 0x800 } // `O_NONBLOCK`
c_pipe_pollin :: i16(1) // `POLLIN`
c_pipe_pollout :: i16(4) // `POLLOUT`
c_pipe_read_chunk :: 65536 // max bytes read from the child's output at once
c_spawn_eintr :: 4 // `EINTR`
c_f_setfd :: 2 // `F_SETFD`
c_f_setfl_nix :: 4 // `F_SETFL`
c_fd_cloexec :: 1 // `FD_CLOEXEC`
c_sys_close_range :: 436 // Linux `SYS_close_range`, the same on all architectures
c_sc_open_max :: $if @os.linux { 4 } $else $if @os.android { 11 } $else { 5 } // `_SC_OPEN_MAX` of `sysconf` (differs per libc)
c_fd_limit_unknown :: 1048576 // descriptors closed in the child if `sysconf` knows no limit
c_spawn_stage_chdir :: 1 // the child failed to change folder
c_spawn_stage_exec :: 2 // the child failed to `execve`
c_spawn_setpgroup :: 0x2 // macOS `POSIX_SPAWN_SETPGROUP`
c_spawn_setsigdef :: 0x4 // macOS `POSIX_SPAWN_SETSIGDEF`
c_spawn_setsigmask :: 0x8 // macOS `POSIX_SPAWN_SETSIGMASK`
c_spawn_cloexec_default :: 0x4000 // macOS `POSIX_SPAWN_CLOEXEC_DEFAULT`, closes all descriptors without file action
c_spawn_failed_code :: 127 // exit code of a child that could not run its program, as in shells

// SigSet is the memory of a C `sigset_t`, 128 bytes with glibc and musl, less on the BSDs.
struct SigSet {
	bits [16]u64
}

// PipePollFd is a C `struct pollfd`.
struct PipePollFd {
	fd      int
	events  i16
	revents i16
}

fn c_pipe_poll(fds &PipePollFd, nfds u64, timeout int) int $foreign libc 'poll'

@[no_macro]
fn c_sigaddset(set &SigSet, sig int) int $foreign libc 'sigaddset'

@[no_macro]
fn c_sigismember(set &SigSet, sig int) int $foreign libc 'sigismember'

fn c_sigpending(set &SigSet) int $foreign libc 'sigpending'

fn c_sigwait(set &SigSet, sig &int) int $foreign libc 'sigwait'

fn c_fcntl(fd int, cmd int, arg int) int $foreign libc 'fcntl'

fn c_sysconf(name int) isize $foreign libc 'sysconf'

fn c_syscall_close_range(number int, first u32, last u32, flags u32) int $foreign libc 'syscall'

fn c_signal(sig int, handler &void) &void $foreign libc 'signal'

@[no_macro]
fn c_sigemptyset(set &SigSet) int $foreign libc 'sigemptyset'

fn c_pthread_sigmask(how int, set &SigSet, old &SigSet) int $foreign libpthread 'pthread_sigmask'

fn c_exit_now(code int) $foreign libc '_exit'

fn (p &Process) unix_spawn_process() int {
	// all the child uses is prepared here, a child of a multi threaded parent can only make async signal safe calls
	t := p.arena.allocator()
	if p.work_folder != '' && !is_abs_path(p.filename) {
		// the child changes folder before `execve`
		p.filename = abs_path(p.filename, t)
	}
	cargv := []&char{cap: p.args.len + 2, @allocator: t}
	cargv << &char(p.filename.str)
	for arg in p.args {
		cargv << &char(arg.str)
	}
	cargv << &char(nil)
	cenvs := []&char{cap: p.env.len + 1, @allocator: t}
	for env_entry in p.env {
		cenvs << &char(env_entry.str)
	}
	cenvs << &char(nil)
	open_max :: c_sysconf(c_sc_open_max)
	fd_limit :: if open_max > isize(0) { int(open_max) } else { c_fd_limit_unknown }
	empty_mask := SigSet{}
	c_sigemptyset(&empty_mask)
	pipeset := [6]int{}
	if p.use_stdio_ctl {
		// pipe read end 0 <- 1 pipe write end, 2 <- 3 and 4 <- 5
		for i := 0; i < 6; i += 2 {
			if !open_cloexec_pipe(&pipeset[i]) {
				p.err = 'pipe() failed: ${posix_get_error_msg(*errno_ptr(), t)}'@(t)
				for k := 0; k < i; k++ {
					fd_close(pipeset[k])
				}
				p.status = .aborted
				return -1
			}
		}
	}
	$if @os.macos {
		// NOTE: `fork` child of multi threaded parent can deadlock in dyld's lazy binding of libc functions
		return p.macos_spawn_process(cargv, cenvs, pipeset)
	}
	status_fds := [2]int{}
	if !open_cloexec_pipe(&status_fds[0]) {
		p.err = 'pipe() failed: ${posix_get_error_msg(*errno_ptr(), t)}'@(t)
		if p.use_stdio_ctl {
			for fd in pipeset {
				fd_close(fd)
			}
		}
		p.status = .aborted
		return -1
	}
	pid :: fork()
	if pid == 0 {
		if p.use_pgroup {
			c_setpgid(0, 0)
		}
		if p.use_stdio_ctl {
			// `dup2` gives the copies no `FD_CLOEXEC`, the pipe ends themselves close on `execve`
			c_dup2(pipeset[0], 0)
			c_dup2(pipeset[3], 1)
			c_dup2(pipeset[5], 2)
		}
		// the status pipe moves to 3, so it survives `close_fds_from` and closes on a successful `execve`
		c_dup2(status_fds[1], 3)
		c_fcntl(3, c_f_setfd, c_fd_cloexec)
		close_fds_from(4, fd_limit)
		// signal mask and ignored signals survive `execve`
		c_signal(c_sigpipe, nil)
		c_pthread_sigmask(c_sig_setmask, &empty_mask, nil)
		if p.work_folder != '' && c_chdir(&char(p.work_folder.str)) != 0 {
			exit_with_spawn_status(c_spawn_stage_chdir)
		}
		c_execve(cargv[0], &&char(cargv.data), &&char(cenvs.data))
		exit_with_spawn_status(c_spawn_stage_exec)
	}
	fd_close(status_fds[1])
	if p.use_stdio_ctl {
		// the parent keeps the write end of child's in, the read ends of child's out and err
		p.stdio_fd[0] = pipeset[1]
		p.stdio_fd[1] = pipeset[2]
		p.stdio_fd[2] = pipeset[4]
		fd_close(pipeset[0])
		fd_close(pipeset[3])
		fd_close(pipeset[5])
	}
	if pid < 0 {
		p.err = 'fork() failed: ${posix_get_error_msg(*errno_ptr(), t)}'@(t)
		fd_close(status_fds[0])
		p.status = .aborted
		return -1
	}
	// status pipe reads end of stream after successful `execve` else errno
	report := [2]int{}
	got := 0
	for got < 8 {
		n :: c_read(status_fds[0], &void(&u8(&report) + isize(got)), usize(8 - got))
		if n > isize(0) {
			got += int(n)
		} else if n == isize(0) || *errno_ptr() != c_spawn_eintr {
			break
		}
	}
	fd_close(status_fds[0])
	if got == 0 {
		return pid
	}
	wait_status := 0
	for c_waitpid(pid, &wait_status, 0) < 0 && *errno_ptr() == c_spawn_eintr {}
	reason :: posix_get_error_msg(report[1], t)
	p.err = if report[0] == c_spawn_stage_chdir {
		'cannot change to folder `${p.work_folder}`: ${reason}'@(t)
	} else {
		'cannot run `${p.filename}`: ${reason}'@(t)
	}
	p.status = .exited
	p.code = c_spawn_failed_code
	return pid
}

// macos_spawn_process starts the child with `posix_spawn` and returns its pid, or `-1`.
fn (p &Process) macos_spawn_process(cargv []&char, cenvs []&char, pipeset [6]int) int {
	t := p.arena.allocator()
	attr := &void(nil)
	actions := &void(nil)
	c_posix_spawnattr_init(&attr)
	c_posix_spawn_file_actions_init(&actions)
	flags := c_spawn_setsigmask | c_spawn_setsigdef | c_spawn_cloexec_default
	if p.use_pgroup {
		flags |= c_spawn_setpgroup
		c_posix_spawnattr_setpgroup(&attr, 0)
	}
	c_posix_spawnattr_setflags(&attr, i16(flags))
	empty_mask := SigSet{}
	c_sigemptyset(&empty_mask)
	c_posix_spawnattr_setsigmask(&attr, &empty_mask)
	default_signals := SigSet{}
	c_sigemptyset(&default_signals)
	c_sigaddset(&default_signals, c_sigpipe)
	c_posix_spawnattr_setsigdefault(&attr, &default_signals)
	if p.use_stdio_ctl {
		c_posix_spawn_file_actions_adddup2(&actions, pipeset[0], 0)
		c_posix_spawn_file_actions_adddup2(&actions, pipeset[3], 1)
		c_posix_spawn_file_actions_adddup2(&actions, pipeset[5], 2)
	} else {
		for fd in 0..3 {
			c_posix_spawn_file_actions_addinherit_np(&actions, fd)
		}
	}
	if p.work_folder != '' {
		c_posix_spawn_file_actions_addchdir_np(&actions, &char(p.work_folder.str))
	}
	pid := 0
	res :: c_posix_spawn(&pid, cargv[0], &actions, &attr, &&char(cargv.data), &&char(cenvs.data))
	c_posix_spawn_file_actions_destroy(&actions)
	c_posix_spawnattr_destroy(&attr)
	if p.use_stdio_ctl {
		// the parent keeps the write end of child's in, the read ends of child's out and err
		p.stdio_fd[0] = pipeset[1]
		p.stdio_fd[1] = pipeset[2]
		p.stdio_fd[2] = pipeset[4]
		fd_close(pipeset[0])
		fd_close(pipeset[3])
		fd_close(pipeset[5])
	}
	if res != 0 {
		reason :: posix_get_error_msg(res, t)
		p.err = if p.work_folder != '' && !is_dir(p.work_folder, t) {
			'cannot change to folder `${p.work_folder}`: ${reason}'@(t)
		} else {
			'cannot run `${p.filename}`: ${reason}'@(t)
		}
		p.status = .exited
		p.code = c_spawn_failed_code
		return -1
	}
	return pid
}

// open_cloexec_pipe opens a pipe into `fds` with ends that close on `execve` and returns `true` on success.
fn open_cloexec_pipe(fds &int) bool {
	// NOTE: currently not `pipe2` because glibc declares it with `_GNU_SOURCE`.
	// Childs of `fork` between `pipe` and `fcntl` close ends and all children close descriptors from 4 up...
	if c_pipe(fds) != 0 {
		return false
	}
	c_fcntl(fds[0], c_f_setfd, c_fd_cloexec)
	c_fcntl(fds[1], c_f_setfd, c_fd_cloexec)
	return true
}

// close_fds_from closes descriptors from `first` up, so the child does not inherit parent files.
fn close_fds_from(first int, fd_limit int) {
	$if @os.linux {
		if c_syscall_close_range(c_sys_close_range, u32(first), u32(0xFFFFFFFF), u32(0)) == 0 {
			return
		}
	}
	for fd in first..fd_limit {
		c_close(fd)
	}
}

// exit_with_spawn_status exits the child with `stage` and `errno` written to the status pipe on descriptor 3.
fn exit_with_spawn_status(stage int) {
	report := [2]int{}
	report[0] = stage
	report[1] = *errno_ptr()
	c_write(3, &void(&report), usize(8))
	c_exit_now(c_spawn_failed_code)
}

fn (p &Process) unix_stop_process() {
	c_kill(p.pid, c_sigstop)
}

fn (p &Process) unix_resume_process() {
	c_kill(p.pid, c_sigcont)
}

fn (p &Process) unix_term_process() {
	c_kill(p.pid, c_sigterm)
}

fn (p &Process) unix_kill_process() {
	c_kill(p.pid, c_sigkill)
}

fn (p &Process) unix_kill_pgroup() {
	c_kill(-p.pid, c_sigkill)
}

fn (p &Process) unix_wait() {
	p.impl_check_pid_status(false, 0)
}

fn (p &Process) unix_wait_timeout(timeout_ms int) bool {
	deadline_ns :: i64(time.sys_mono_now()) + i64(timeout_ms) * 1000000
	for p.unix_is_alive() {
		if i64(time.sys_mono_now()) >= deadline_ns {
			return false
		}
		time.sleep(2 * time.millisecond)
	}
	return true
}

fn (p &Process) unix_is_alive() bool {
	return p.impl_check_pid_status(true, c_wnohang)
}

fn (p &Process) impl_check_pid_status(exit_early_on_ret0 bool, waitpid_options int) bool {
	cstatus := 0
	ret := -1
	$if !@os.wasm32_emcc {
		ret = c_waitpid(p.pid, &cstatus, waitpid_options)
	}
	p.code = ret
	if ret == -1 {
		p.err = posix_get_error_msg(*errno_ptr(), p.arena.allocator())
		return false
	}
	if exit_early_on_ret0 && ret == 0 {
		return true
	}
	status :: posix_wait4_to_exit_status(cstatus)
	pret := status.ret
	if status.is_signaled {
		p.status = .aborted
		p.err = 'Terminated by signal ${pret:2d} (${sigint_to_signal_name(pret)})'@(p.arena.allocator())
		pret += 128
	} else {
		p.status = .exited
	}
	p.code = pret
	return false
}

// // unix_posix_spawn starts the process with `posix_spawn` (the standard I/O redirected to `pipeset` with
// // `use_stdio_ctl`), `none` if it fails.
// fn (p &Process) unix_posix_spawn(pipeset [6]int) ?int {
// 	t := p.arena.allocator()
// 	fa := t.alloc(u64(c_spawn_file_actions_size))
// 	c_posix_spawn_file_actions_init(fa)
// 	defer {
// 		c_posix_spawn_file_actions_destroy(fa)
// 	}
// 	if p.use_stdio_ctl {
// 		// as the `fork` child does: the parent ends closed, the child ends as its stdio
// 		c_posix_spawn_file_actions_addclose(fa, pipeset[1])
// 		c_posix_spawn_file_actions_addclose(fa, pipeset[2])
// 		c_posix_spawn_file_actions_addclose(fa, pipeset[4])
// 		c_posix_spawn_file_actions_adddup2(fa, pipeset[0], 0)
// 		c_posix_spawn_file_actions_adddup2(fa, pipeset[3], 1)
// 		c_posix_spawn_file_actions_adddup2(fa, pipeset[5], 2)
// 		c_posix_spawn_file_actions_addclose(fa, pipeset[0])
// 		c_posix_spawn_file_actions_addclose(fa, pipeset[3])
// 		c_posix_spawn_file_actions_addclose(fa, pipeset[5])
// 	}
// 	cargv := []&char{cap: p.args.len + 2, @allocator: t}
// 	cargv << &char(p.filename.str)
// 	for i in 0..p.args.len {
// 		cargv << &char(p.args[i].str)
// 	}
// 	cargv << &char(nil)
// 	cenvs := []&char{cap: p.env.len + 1, @allocator: t}
// 	for i in 0..p.env.len {
// 		cenvs << &char(p.env[i].str)
// 	}
// 	cenvs << &char(nil)
// 	pid := 0
// 	if c_posix_spawn(&pid, &char(p.filename.str), fa, nil, &&char(cargv.data), &&char(cenvs.data)) != 0 {
// 		return none
// 	}
// 	if p.use_stdio_ctl {
// 		p.stdio_fd[0] = pipeset[1] // store the write end of child's in
// 		p.stdio_fd[1] = pipeset[2] // store the read end of child's out
// 		p.stdio_fd[2] = pipeset[4] // store the read end of child's err
// 		// close the rest of the pipe fds, the parent does not need them
// 		fd_close(pipeset[0])
// 		fd_close(pipeset[3])
// 		fd_close(pipeset[5])
// 	}
// 	return pid
// }

// unix_run_with_input is `run_with_input` on POSIX systems.
fn (p &Process) unix_run_with_input(input []u8, output &strings.Builder, config RunWithInputConfig) !int {
	if p.status != .not_started {
		return error('os: run_with_input needs a process that has not started'@error)
	}
	p.use_stdio_ctl = true
	p._spawn()
	if p.status != .running {
		return error('os: ${p.err}'@error)
	}
	start_len :: output.len
	deadline_ns :: i64(time.sys_mono_now()) + i64(config.timeout_ms) * 1000000
	p.unix_pump_stdio(input, output, config.output_max, deadline_ns) or {
		p.unix_kill_process()
		p.unix_wait()
		output.len = start_len
		return err
	}
	for p.unix_is_alive() {
		if i64(time.sys_mono_now()) > deadline_ns {
			p.unix_kill_process()
			p.unix_wait()
			output.len = start_len
			return error('os: `${p.filename}` did not exit in time and was killed'@error)
		}
		time.sleep(2 * time.millisecond)
	}
	if p.status == .running {
		return error('os: waitpid() failed: ${p.err}'@error)
	}
	return p.code
}

// unix_pump_stdio pumps `input` to child `p`, its output to `output` and its errors to stderr.
// unix_pump_stdio returns once `p` closed its output and error, or an error past `deadline_ns` or `output_max`.
fn (p &Process) unix_pump_stdio(input []u8, output &strings.Builder, output_max int, deadline_ns i64) ! {
	start_len :: output.len
	for fd in p.stdio_fd {
		c_fcntl(fd, c_f_setfl_nix, c_fcntl(fd, c_f_getfl_nix, 0) | c_o_nonblock_nix)
	}
	if input.len == 0 {
		p.close_stdio_fd(0)
	}
	poll_fds := [3]PipePollFd{}
	stdio_index := [3]int{}
	error_bytes := [4096]u8{}
	sent := 0
	for p.stdio_fd[0] >= 0 || p.stdio_fd[1] >= 0 || p.stdio_fd[2] >= 0 {
		if i64(time.sys_mono_now()) > deadline_ns {
			return error('os: `${p.filename}` timed out and was killed'@error)
		}
		watched := 0
		for i in 0..3 {
			if p.stdio_fd[i] >= 0 {
				poll_fds[watched] = PipePollFd{
					fd:     p.stdio_fd[i]
					events: if i == 0 { c_pipe_pollout } else { c_pipe_pollin }
				}
				stdio_index[watched] = i
				watched++
			}
		}
		if c_pipe_poll(&poll_fds[0], u64(watched), 100) < 0 && *errno_ptr() != c_spawn_eintr {
			return error('os: poll() failed: ${posix_get_error_msg(*errno_ptr(), context.error_allocator)}'@error)
		}
		for k in 0..watched {
			if poll_fds[k].revents == i16(0) {
				continue
			}
			i :: stdio_index[k]
			if i == 0 {
				written :: write_ignoring_sigpipe(p.stdio_fd[0], &u8(input.data) + isize(sent), input.len - sent)
				if written > isize(0) {
					sent += int(written)
				} else if !is_retry_errno(int(-written)) {
					// the child closed its input, what it read is all it wants
					sent = input.len
				}
				if sent >= input.len {
					p.close_stdio_fd(0)
				}
			} else if i == 1 {
				// one byte past the cap tells a child that wrote too much
				chunk :: int_min(output_max - (output.len - start_len) + 1, c_pipe_read_chunk)
				output.ensure_cap(output.len + chunk)
				got :: c_read(p.stdio_fd[1], &u8(output.data) + isize(output.len), usize(chunk))
				if got > isize(0) {
					output.len += int(got)
				} else if got == isize(0) {
					p.close_stdio_fd(1)
				} else if !is_retry_errno(*errno_ptr()) {
					reason :: posix_get_error_msg(*errno_ptr(), context.error_allocator)
					return error('os: reading the output of `${p.filename}` failed: ${reason}'@error)
				}
				if output.len - start_len > output_max {
					return error('os: `${p.filename}` wrote more than ${output_max} bytes and was killed'@error)
				}
			} else {
				got :: c_read(p.stdio_fd[2], &error_bytes[0], usize(error_bytes.len))
				if got > isize(0) {
					c_write(2, &error_bytes[0], usize(got))
				} else if got == isize(0) || !is_retry_errno(*errno_ptr()) {
					p.close_stdio_fd(2)
				}
			}
		}
	}
}

// is_retry_errno returns `true` if `code` says a non-blocking call should be tried again later.
fn is_retry_errno(code int) bool {
	return code == c_spawn_eagain || code == c_spawn_eintr
}

// write_ignoring_sigpipe writes a maximum of `len` bytes from `buf` to pipe `fd` with `SIGPIPE` blocked, so a child
// that exits without reading its input does not end the parent. It returns the bytes written, or minus errno.
fn write_ignoring_sigpipe(fd int, buf &u8, len int) isize {
	pipe_set := SigSet{}
	old_set := SigSet{}
	pending_set := SigSet{}
	c_sigemptyset(&pipe_set)
	c_sigaddset(&pipe_set, c_sigpipe)
	c_pthread_sigmask(c_sig_block, &pipe_set, &old_set)
	c_sigpending(&pending_set)
	was_pending :: c_sigismember(&pending_set, c_sigpipe) == 1
	written :: c_write(fd, &void(buf), usize(len))
	write_errno :: *errno_ptr()
	if written < isize(0) && write_errno == c_epipe && !was_pending {
		// the `SIGPIPE` of this write is taken before unblocking would deliver it, if the OS kept it pending
		c_sigpending(&pending_set)
		if c_sigismember(&pending_set, c_sigpipe) == 1 {
			sig := 0
			c_sigwait(&pipe_set, &sig)
		}
	}
	c_pthread_sigmask(c_sig_setmask, &old_set, nil)
	return if written < isize(0) { -isize(write_errno) } else { written }
}
