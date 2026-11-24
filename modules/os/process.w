// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings

// - ProcessState.not_started - the process has not yet started
// - ProcessState.running - the process is currently running
// - ProcessState.stopped - the process was running, but was stopped temporarily
// - ProcessState.exited - the process has finished/exited
// - ProcessState.aborted - the process was terminated by a signal
// - ProcessState.closed - the process resources like opened file descriptors were freed/discarded, final state.
pub enum ProcessState {
	not_started
	running
	stopped
	exited
	aborted
	closed
}

pub struct Process {
	filename         string // the process's command file path
	pid              int // the PID of the process
	code             int = -1 // the exit code of the process, != -1 *only* when status is .exited *and* the process was not aborted
	status           ProcessState = .not_started // the current status of the process
	err              string // if the process fails, contains the reason why
	args             []string // the arguments that the command takes
	work_folder      string // the initial working folder of the process. When '', reuse the same folder as the parent process.
	env_is_custom    bool // true, when the environment was customized with .set_environment
	env              []string // the environment with which the process was started  (list of 'var=val')
	use_stdio_ctl    bool // when true, then you can use p.stdin_write(), p.stdout_slurp() and p.stderr_slurp()
	use_pgroup       bool // when true, the process will create a new process group, enabling .signal_pgkill()
	stdio_fd         [3]int // the stdio file descriptors for the child process, used only by the nix implementation
	wdata            &void // the WProcess; used only by the windows implementation
	create_no_window bool // sets a value indicating whether to start the process in a new window, The default is false; used only by the windows implementation
	arena            mem.Arena // holds the strings and arrays above, and the WProcess
	allocator        mem.Allocator // the allocator of the `Process` and its `arena`
}

// new_process - create a new process descriptor (allocated via `a`).
// NOTE: new does NOT start the new process.
// That is done because you may want to customize it first,
// by calling different set_ methods on it.
// In order to start it, call p.run() or p.wait()
pub fn new_process(filename string, a mem.Allocator) &Process {
	alloc :: __pick_allocator(a, context.@allocator)
	p := &Process{
		stdio_fd:   [3]int{-1, -1, -1}
		allocator:  alloc
		@allocator: alloc
	}
	p.arena = mem.make_arena(grow: true, allocator: alloc)
	p.filename = filename.clone(p.arena.allocator())
	return p
}

// set_args - set the arguments for the new process.
pub fn (p &Process) set_args(pargs []string) {
	if p.status != .not_started {
		return
	}
	t := p.arena.allocator()
	p.args = []string{cap: pargs.len, @allocator: t}
	for arg in pargs {
		p.args << arg.clone(t)
	}
	return
}

// set_work_folder - set the initial working folder for the new process.
// If you do not set it, it will reuse the current working folder of the parent process.
pub fn (p &Process) set_work_folder(path string) {
	if p.status != .not_started {
		return
	}
	p.work_folder = real_path(path, p.arena.allocator())
	return
}

// set_environment sets complete environment of a new process to `envs`.
pub fn (p &Process) set_environment(envs #[string]string) {
	if p.status != .not_started {
		return
	}
	t := p.arena.allocator()
	p.env_is_custom = true
	p.env = []string{@allocator: t}
	for k, v in envs {
		p.env << '${k}=${v}'@(t)
	}
	return
}

// set_environment_entries sets the whole environment of the new process to `entries`, each `NAME=VALUE`.
pub fn (p &Process) set_environment_entries(entries []string) {
	if p.status != .not_started {
		return
	}
	t := p.arena.allocator()
	p.env_is_custom = true
	p.env = []string{cap: entries.len, @allocator: t}
	for entry in entries {
		p.env << entry.clone(t)
	}
}

// set_environment_variable sets variable `name` to `value` in environment of the process `p`.
// NOTE: any other variables are from parent process, or an earlier `set_environment`
pub fn (p &Process) set_environment_variable(name string, value string) {
	if p.status != .not_started {
		return
	}
	if !p.env_is_custom {
		p.inherit_environment()
		p.env_is_custom = true
	}
	t := p.arena.allocator()
	entry :: '${name}=${value}'@(t)
	for i in 0..p.env.len {
		if is_environment_entry_of(p.env[i], name) {
			p.env[i] = entry
			return
		}
	}
	p.env << entry
}

// inherit_environment inherits environment of a new process to from the parent process.
fn (p &Process) inherit_environment() {
	t := p.arena.allocator()
	p.env = []string{@allocator: t}
	current_environment :: environ(t)
	for k, v in current_environment {
		p.env << '${k}=${v}'@(t)
	}
}

// TODO: rename this at some point
// is_environment_entry_of returns `true` if `entry` (`NAME=VALUE`) sets variable `name`.
// NOTE: on Windows variable names are compared case *insensitive*
fn is_environment_entry_of(entry string, name string) bool {
	if entry.len <= name.len || entry[int(name.len)] != `=` {
		return false
	}
	for i in 0..int(name.len) {
		x := entry[i]
		y := name[i]
		$if @os.windows {
			if x >= `a` && x <= `z` {
				x = x - 32
			}
			if y >= `a` && y <= `z` {
				y = y - 32
			}
		}
		if x != y {
			return false
		}
	}
	return true
}

// The kind of the pipe file descriptor, that is used for communicating with the child process
pub enum ChildProcessPipeKind {
	stdin
	stdout
	stderr
}

// signal_kill kills the process, after that it is no longer running.
pub fn (p &Process) signal_kill() {
	if p.status !in [.running, .stopped] {
		return
	}
	p._signal_kill()
	p.status = .aborted
}

// signal_term terminates the process.
pub fn (p &Process) signal_term() {
	if p.status !in [.running, .stopped] {
		return
	}
	p._signal_term()
}

// signal_pgkill kills the whole process group.
pub fn (p &Process) signal_pgkill() {
	if p.status !in [.running, .stopped] {
		return
	}
	p._signal_pgkill()
}

// signal_stop stops the process, you can resume it with p.signal_continue().
pub fn (p &Process) signal_stop() {
	if p.status != .running {
		return
	}
	p._signal_stop()
	p.status = .stopped
}

// signal_continue tell a stopped process to continue/resume its work.
pub fn (p &Process) signal_continue() {
	if p.status != .stopped {
		return
	}
	p._signal_continue()
	p.status = .running
}

// wait for a process to finish.
// NOTE: You have to call p.wait(), otherwise a finished process
// would get to a zombie state, and its resources will not get
// released fully, until its parent process exits.
// NOTE: This call will block the calling process until the child
// process is finished.
pub fn (p &Process) wait() {
	if p.status == .not_started {
		p._spawn()
	}
	if p.status !in [.running, .stopped] {
		return
	}
	p._wait()
}

// wait_timeout waits at most `timeout_ms` milliseconds for the process to finish.
// wait_timeout returns `true` if the process finished, `false` if it still runs.
pub fn (p &Process) wait_timeout(timeout_ms int) bool {
	if p.status == .not_started {
		p._spawn()
	}
	if p.status !in [.running, .stopped] {
		return true
	}
	$if @os.windows {
		return p.win_wait_timeout(timeout_ms)
	} $else {
		return p.unix_wait_timeout(timeout_ms)
	}
}

@[params]
pub struct RunWithInputConfig {
	timeout_ms int = 30000 // process is killed after this long
	output_max int = 67108864 // process is killed if it writes more than this amount of bytes to STDOUT
}

// run_with_input runs `p` with `input` as standard input and appends its standard output to `output`.
// run_with_input returns exit code, or `128` plus signal number, or an error if `p` can not run or exceeds limits in `config`.
// NOTE: POSIX only. Standard error of `p` goes to the parent's.
pub fn (p &Process) run_with_input(input []u8, output &strings.Builder, config RunWithInputConfig) !int {
	$if @os.windows || @os.wasm32_emcc {
		return error('os: Process.run_with_input is not supported on this OS')
	} $else {
		return p.unix_run_with_input(input, output, config)
	}
}

// free the OS resources associated with the process.
// Can be called multiple times, but will free the resources just once.
// This sets the process state to .closed, which is final.
pub fn (p &Process) close() {
	if p.status in [.not_started, .closed] {
		return
	}
	p.status = .closed
	$if !@os.windows {
		for i in 0..3 {
			p.close_stdio_fd(i)
		}
	}
}

// free closes the process and frees it, its strings and arrays.
pub fn (p &Process) free() {
	p.close()
	p.arena.free()
	p.allocator.free(p)
}

// _spawn should not be called directly, but only by p.run()/p.wait().
// It encapsulates the fork/execve mechanism that allows the
// asynchronous starting of the new child process.
fn (p &Process) _spawn() int {
	if !p.env_is_custom {
		p.inherit_environment()
	}
	pid := 0
	$if @os.windows {
		pid = p.win_spawn_process()
	} $else {
		pid = p.unix_spawn_process()
	}
	p.pid = pid
	if p.status == .not_started {
		p.status = .running
	}
	return 0
}

// is_alive query whether the process is still alive.
pub fn (p &Process) is_alive() bool {
	res := false
	if p.status in [.running, .stopped] {
		res = p._is_alive()
	}
	$if @d.trace_process_is_alive {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, res: ${res}'@temp)
	}
	return res
}

//
pub fn (p &Process) set_redirect_stdio() {
	p.use_stdio_ctl = true
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}'@temp)
	}
}

// stdin_write will write the string `s`, to the stdin pipe of the child process.
pub fn (p &Process) stdin_write(s string) {
	p._check_redirection_call(@code.fn)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, s.len: ${s.len}, s: `${s}`'@temp)
	}
	p._write_to(.stdin, s)
}

// close_stdin closes the stdin pipe of the child process, the child then reads an end of file.
pub fn (p &Process) close_stdin() {
	p._check_redirection_call(@code.fn)
	$if @os.windows {
		p.win_close_stdin()
	} $else {
		p.close_stdio_fd(0)
	}
}

// stdout_slurp will read from the stdout pipe (allocated via `a`).
// It will block until it either reads all the data, or until the pipe is closed (end of file).
pub fn (p &Process) stdout_slurp(a mem.Allocator) string {
	p._check_redirection_call(@code.fn)
	res :: p._slurp_from(.stdout, a)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, res.len: ${res.len}, res: `${res}`'@temp)
	}
	return res
}

// stderr_slurp will read from the stderr pipe (allocated via `a`).
// It will block until it either reads all the data, or until the pipe is closed (end of file).
pub fn (p &Process) stderr_slurp(a mem.Allocator) string {
	p._check_redirection_call(@code.fn)
	res :: p._slurp_from(.stderr, a)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, res.len: ${res.len}, res: `${res}`'@temp)
	}
	return res
}

// stdout_read reads a block of data, from the stdout pipe of the child process (allocated via `a`).
// It will block, if there is no data to be read. Call .is_pending() to check if
// there is data to be read, if you do not want to block.
pub fn (p &Process) stdout_read(a mem.Allocator) string {
	p._check_redirection_call(@code.fn)
	res :: p._read_from(.stdout, a)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, res.len: ${res.len}, res: `${res}`'@temp)
	}
	return res
}

// stderr_read reads a block of data, from the stderr pipe of the child process (allocated via `a`).
// It will block, if there is no data to be read. Call .is_pending() to check if
// there is data to be read, if you do not want to block.
pub fn (p &Process) stderr_read(a mem.Allocator) string {
	p._check_redirection_call(@code.fn)
	res :: p._read_from(.stderr, a)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, res.len: ${res.len}, res: `${res}`'@temp)
	}
	return res
}

// pipe_read reads a block of data, from the given pipe of the child process (allocated via `a`).
// It will return `none`, if there is no data to be read, *without blocking*.
pub fn (p &Process) pipe_read(pkind ChildProcessPipeKind, a mem.Allocator) ?string {
	p._check_redirection_call(@code.fn)
	if !p._is_pending(pkind) {
		$if @d.trace_process_pipes {
			eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, no pending data'@temp)
		}
		return none
	}
	res :: p._read_from(pkind, a)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, res.len: ${res.len}, res: `${res}`'@temp)
	}
	return res
}

// is_pending returns whether there is data to be read from child process's pipe corresponding to `pkind`.
// For example `if p.is_pending(.stdout) { println(p.stdout_read()) }` will not block indefinitely.
pub fn (p &Process) is_pending(pkind ChildProcessPipeKind) bool {
	p._check_redirection_call(@code.fn)
	res :: p._is_pending(pkind)
	$if @d.trace_process_pipes {
		eprintln('${@code.file}:${@code.line}, ${@code.fn}, pid: ${p.pid}, status: ${p.status}, pkind: ${pkind}, res: ${res}'@temp)
	}
	return res
}

// _read_from should be called only from .stdout_read/0, .stderr_read/0 and .pipe_read/1.
fn (p &Process) _read_from(pkind ChildProcessPipeKind, a mem.Allocator) string {
	$if @os.windows {
		s :: p.win_read_string(int(pkind), 4096, a)
		return s.s
	} $else {
		return fd_read_string(p.stdio_fd[int(pkind)], 4096, a)
	}
}

// _slurp_from should be called only from stdout_slurp() and stderr_slurp().
fn (p &Process) _slurp_from(pkind ChildProcessPipeKind, a mem.Allocator) string {
	$if @os.windows {
		return p.win_slurp(int(pkind), a)
	} $else {
		arena := mem.make_arena(grow: true)
		defer {
			arena.free()
		}
		return fd_slurp(p.stdio_fd[int(pkind)], arena.allocator()).join('', a)
	}
}

// _write_to should be called only from stdin_write().
fn (p &Process) _write_to(pkind ChildProcessPipeKind, s string) {
	$if @os.windows {
		p.win_write_string(int(pkind), s)
	} $else {
		fd_write(p.stdio_fd[int(pkind)], s)
	}
}

// _is_pending should be called only from is_pending().
fn (p &Process) _is_pending(pkind ChildProcessPipeKind) bool {
	$if @os.windows {
		return p.win_is_pending(int(pkind))
	} $else {
		return fd_is_pending(p.stdio_fd[int(pkind)])
	}
	return false
}

// _check_redirection_call should be called just by stdxxx methods.
fn (p &Process) _check_redirection_call(fn_name string) {
	if !p.use_stdio_ctl {
		panic('Call p.set_redirect_stdio() before calling p.${fn_name}'@temp)
	}
	if p.status == .not_started {
		panic('Call p.${fn_name}() after you have called p.run()'@temp)
	}
}

fn (p &Process) _signal_stop() {
	$if @os.windows {
		p.win_stop_process()
	} $else {
		p.unix_stop_process()
	}
}

fn (p &Process) _signal_continue() {
	$if @os.windows {
		p.win_resume_process()
	} $else {
		p.unix_resume_process()
	}
}

fn (p &Process) _signal_kill() {
	$if @os.windows {
		p.win_kill_process()
	} $else {
		p.unix_kill_process()
	}
}

fn (p &Process) _signal_term() {
	$if @os.windows {
		p.win_term_process()
	} $else {
		p.unix_term_process()
	}
}

fn (p &Process) _signal_pgkill() {
	$if @os.windows {
		p.win_kill_pgroup()
	} $else {
		p.unix_kill_pgroup()
	}
}

// close_stdio_fd closes the parent end of the child's standard input (`0`), output (`1`) or error (`2`).
fn (p &Process) close_stdio_fd(i int) {
	if p.stdio_fd[i] > 0 {
		fd_close(p.stdio_fd[i])
	}
	p.stdio_fd[i] = -1
}

fn (p &Process) _wait() {
	$if @os.windows {
		p.win_wait()
	} $else {
		p.unix_wait()
	}
}

fn (p &Process) _is_alive() bool {
	$if @os.windows {
		return p.win_is_alive()
	} $else {
		return p.unix_is_alive()
	}
}

// run starts the new process.
pub fn (p &Process) run() {
	if p.status != .not_started {
		return
	}
	p._spawn()
}

$if @os.windows {
	$load './process_windows.w'
} $else {
	$load './process_nix.w'
}

// windows_command_line returns the Windows command line running program `filename` with `args`.
// A `.bat` or `.cmd` file runs through `cmd.exe /c` with arguments escaped so `cmd.exe` passes them unchanged.
pub fn windows_command_line(filename string, args []string, a mem.Allocator) !string {
	alloc :: __pick_allocator(a, context.@allocator)
	if filename.contains_u8(`"`) || filename.ends_with('\\') {
		return error('os: a Windows program path can not contain `"` or end with `\\`, got `${filename}`'@error)
	}
	is_batch :: is_windows_batch_file(filename)
	sb := strings.new_builder(128, alloc)
	defer {
		sb.free()
	}
	if is_batch {
		// `/e:ON` enables the `%cd:~,%` escape of `%`, `/v:OFF` keeps `!` as is and `/d` skips AutoRun commands
		sb.write_string('cmd.exe /e:ON /v:OFF /d /c "')
	}
	sb.write_u8(`"`)
	sb.write_string(filename)
	sb.write_u8(`"`)
	for arg in args {
		sb.write_u8(` `)
		if is_batch {
			if arg.contains_u8(`\r`) || arg.contains_u8(`\n`) {
				return error('os: an argument of a batch file can not contain a line break, got `${arg}`'@error)
			}
			write_windows_batch_arg(sb, arg)
		} else {
			write_windows_arg(sb, arg)
		}
	}
	if is_batch {
		sb.write_u8(`"`)
	}
	return sb.clone(alloc)
}

// is_windows_batch_file returns `true` if `filename` ends with `.bat` or `.cmd` in any case.
fn is_windows_batch_file(filename string) bool {
	if filename.len < 4 {
		return false
	}
	ext := [4]u8{}
	for i in 0..4 {
		c := filename[int(filename.len) - 4 + i]
		if c >= `A` && c <= `Z` {
			c = c + 32
		}
		ext[i] = c
	}
	if ext[0] != `.` {
		return false
	}
	return (ext[1] == `b` && ext[2] == `a` && ext[3] == `t`) || (ext[1] == `c` && ext[2] == `m` && ext[3] == `d`)
}

// write_backslashes writes `count` backslashes to `sb`.
fn write_backslashes(sb strings.Builder, count int) {
	for _ in 0..count {
		sb.write_u8(`\\`)
	}
}

// write_windows_arg writes `arg` quoted for the `CommandLineToArgvW` rules of a program to `sb`.
fn write_windows_arg(sb strings.Builder, arg string) {
	is_quoted :: arg.len == u32(0) || arg.contains_u8(` `) || arg.contains_u8(`\t`)
	if is_quoted {
		sb.write_u8(`"`)
	}
	// backslashes are literal, except before a `"`, where they and the `"` are escaped
	backslashes := 0
	for i in 0..int(arg.len) {
		c :: arg[i]
		if c == `\\` {
			backslashes++
		} else {
			if c == `"` {
				write_backslashes(sb, backslashes + 1)
			}
			backslashes = 0
		}
		sb.write_u8(c)
	}
	if is_quoted {
		write_backslashes(sb, backslashes)
		sb.write_u8(`"`)
	}
}

// write_windows_batch_arg writes `arg` escaped for a batch file run by `cmd.exe /c` to `sb`.
fn write_windows_batch_arg(sb strings.Builder, arg string) {
	// all ASCII symbols are quoted, except the ones known to be safe (the BatBadBut rules)
	is_quoted := arg.len == u32(0) || arg.ends_with('\\')
	for i in 0..int(arg.len) {
		c :: arg[i]
		if c < 0x80 && !c.is_letter() && !c.is_digit() && !'#$*+-./:?@\\_'.contains_u8(c) {
			is_quoted = true
		}
	}
	if is_quoted {
		sb.write_u8(`"`)
	}
	backslashes := 0
	for i in 0..int(arg.len) {
		c :: arg[i]
		if c == `\\` {
			backslashes++
		} else {
			if c == `"` {
				// a `"` is escaped by doubling it, the backslashes before it too
				write_backslashes(sb, backslashes)
				sb.write_u8(`"`)
			} else if c == `%` {
				// `%cd:~,%` expands to nothing, which stops `cmd.exe` from expanding `%NAME%`
				sb.write_string('%%cd:~,')
			}
			backslashes = 0
		}
		sb.write_u8(c)
	}
	if is_quoted {
		write_backslashes(sb, backslashes)
		sb.write_u8(`"`)
	}
}
