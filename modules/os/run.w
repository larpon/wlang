// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import strings
$import time

@[params]
pub struct RunConfig {
	work_dir   string // start child process in this directory, use current directory if empty
	env        #[string]string // ENV variables added to/replaced in child process
	stdin      string // send to child process STDIN after start
	timeout_ms int // kill child process after ms, no timeout if <= 0
	allocator  mem.Allocator
}

pub struct RunResult {
	exit_code int // exit code of the child process, `-1` if it could not run or was killed
	output    string // STDOUT + STDERR in order // TODO: split/record timestamp and have a .join() ???
	timed_out bool // `true` = killed after `RunConfig.timeout_ms`
}

// run runs `args[0]` with arguments `args[1..]`.
// run waits for the process to exit before returning the exit code and output of the process.
// NOTE: `args` are passed *as is* and does not use an OS shel, so quoting is not needed (see `execute` for shell commands).
pub fn run(args []string, config RunConfig) RunResult {
	a :: __pick_allocator(config.allocator, context.@allocator)
	if args.len == 0 {
		return RunResult{
			exit_code: -1
			output:    'no command given'.clone(a)
		}
	}
	exe := executable_in_path(args[0], a)
	p := new_process(exe, a)
	defer {
		p.close()
		p.free()
		if exe.str != args[0].str {
			a.free(exe.str)
		}
	}

	// the process keeps copies of the arguments and the environment
	child_args := []string{cap: args.len, @allocator: a}
	for i := 1; i < args.len; i++ {
		child_args << args[i]
	}
	p.set_args(child_args)
	child_args.free()
	if config.work_dir != '' {
		p.set_work_folder(config.work_dir)
	}
	for name, value in config.env {
		p.set_environment_variable(name, value)
	}
	p.set_redirect_stdio()
	p.run()
	if p.status != .running && p.status != .exited {
		return RunResult{
			exit_code: -1
			output:    'could not run `${exe}`: ${p.err}'@(a)
		}
	}
	if config.stdin != '' {
		p.stdin_write(config.stdin)
	}
	p.close_stdin()
	out := strings.new_builder(4096, a)
	sw := time.new_stopwatch()
	timed_out := false
	for p.is_alive() {
		is_idle := true
		if s := p.pipe_read(.stdout, a) {
			out.write_string(s)
			a.free(s.str)
			is_idle = false
		}
		if s := p.pipe_read(.stderr, a) {
			out.write_string(s)
			a.free(s.str)
			is_idle = false
		}
		if config.timeout_ms > 0 && sw.elapsed().milliseconds() > i64(config.timeout_ms) {
			p.signal_kill()
			timed_out = true
			break
		}
		if is_idle {
			time.sleep(time.millisecond)
		}
	}
	stdout_rest :: p.stdout_slurp(a)
	stderr_rest :: p.stderr_slurp(a)
	out.write_string(stdout_rest)
	out.write_string(stderr_rest)
	a.free(stdout_rest.str)
	a.free(stderr_rest.str)
	p.wait()
	defer {
		out.free()
	}
	return RunResult{
		exit_code: if timed_out { -1 } else { p.code }
		output:    out.clone(a)
		timed_out: timed_out
	}
}

// executable_in_path returns the path of `exe` in `PATH` if it has no directory part, `exe` otherwise.
fn executable_in_path(exe string, a mem.Allocator) string {
	if exe.contains_u8(`/`) || exe.contains_u8(`\\`) {
		return exe
	}
	return find_abs_path_of_executable(exe, a) or { exe }
}
