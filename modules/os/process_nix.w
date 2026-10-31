// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
fn c_setpgid(pid i32, pgid i32) i32 $foreign libc 'setpgid'

fn c_pipe(fds &int) int $foreign libc 'pipe'

fn c_dup2(oldfd int, newfd int) int $foreign libc 'dup2'

fn c_kill(pid int, sig int) int $foreign libc 'kill'

fn c_waitpid(pid int, wstatus &int, options int) int $foreign libc 'waitpid'

// fn c_posix_spawn(pid &int, path &char, file_actions &void, attrp &void, argv &&char, envp &&char) int $foreign libc 'posix_spawn'

// fn c_posix_spawn_file_actions_init(fa &void) int $foreign libc 'posix_spawn_file_actions_init'

// fn c_posix_spawn_file_actions_adddup2(fa &void, fd int, newfd int) int $foreign libc 'posix_spawn_file_actions_adddup2'

// fn c_posix_spawn_file_actions_addclose(fa &void, fd int) int $foreign libc 'posix_spawn_file_actions_addclose'

// fn c_posix_spawn_file_actions_destroy(fa &void) int $foreign libc 'posix_spawn_file_actions_destroy'

// c_spawn_file_actions_size is the size reserved for a C `posix_spawn_file_actions_t`, 80 bytes with glibc.
// c_spawn_file_actions_size :: 256

// TODO: needs a C header parser:
// C `<signal.h>` `SIGKILL`, `SIGTERM`, `SIGSTOP`, `SIGCONT` and `<sys/wait.h>` `WNOHANG`
c_sigkill :: 9
c_sigterm :: 15
c_sigstop :: $if @os.macos || @os.freebsd || @os.openbsd { 17 } $else { 19 }
c_sigcont :: $if @os.macos || @os.freebsd || @os.openbsd { 19 } $else { 18 }
c_wnohang :: 1

fn (p &Process) unix_spawn_process() int {
	pipeset := [6]int{}
	if p.use_stdio_ctl {
		dont_care := c_pipe(&pipeset[0]) // pipe read end 0 <- 1 pipe write end
		dont_care = c_pipe(&pipeset[2]) // pipe read end 2 <- 3 pipe write end
		dont_care = c_pipe(&pipeset[4]) // pipe read end 4 <- 5 pipe write end
		_ = dont_care // using `_` directly on each above `pipe` fails to avoid C compiler generate an `-Wunused-result` warning
	}
	// NOTE: `posix_spawn` does not copy the parent's address space like `fork` does, it may only pay off with a big
	// parent heap, e.g. with `tune_malloc` (`cmd/wlang.w`), so it is disabled for now.
	// if !p.use_pgroup && p.work_folder == '' {
	// 	// `posix_spawn` does not copy the address space like `fork` does: no copy-on-write faults for a big parent
	// 	if pid := p.unix_posix_spawn(pipeset) {
	// 		return pid
	// 	}
	// }
	pid := fork()
	if pid != 0 {
		// This is the parent process after the fork.
		// NOTE: pid contains the process ID of the child process
		if p.use_stdio_ctl {
			p.stdio_fd[0] = pipeset[1] // store the write end of child's in
			p.stdio_fd[1] = pipeset[2] // store the read end of child's out
			p.stdio_fd[2] = pipeset[4] // store the read end of child's err
			// close the rest of the pipe fds, the parent does not need them
			fd_close(pipeset[0])
			fd_close(pipeset[3])
			fd_close(pipeset[5])
		}
		return pid
	}
	//
	// Here, we are in the child process.
	// It still shares file descriptors with the parent process,
	// but it is otherwise independent and can do stuff *without*
	// affecting the parent process.
	//
	if p.use_pgroup {
		c_setpgid(0, 0)
	}
	if p.use_stdio_ctl {
		// Redirect the child standard in/out/err to the pipes that
		// were created in the parent.
		// Close the parent's pipe fds, the child do not need them:
		fd_close(pipeset[1])
		fd_close(pipeset[2])
		fd_close(pipeset[4])
		// redirect the pipe fds to the child's in/out/err fds:
		c_dup2(pipeset[0], 0)
		c_dup2(pipeset[3], 1)
		c_dup2(pipeset[5], 2)
		// close the pipe fdsx after the redirection
		fd_close(pipeset[0])
		fd_close(pipeset[3])
		fd_close(pipeset[5])
	}
	t := p.arena.allocator()
	if p.work_folder != '' {
		if !is_abs_path(p.filename) {
			// Ensure p.filename contains an absolute path, so it
			// can be located reliably, even after changing the
			// current folder in the child process:
			p.filename = abs_path(p.filename, t)
		}
		chdir(p.work_folder) or {}
	}
	execve(p.filename, p.args, p.env, t) or {
		eprintln(err.msg())
		exit(1)
	}
	return 0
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
