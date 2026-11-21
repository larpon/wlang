// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import runtime

@[params]
pub struct Config {
	jobs      int // number of parallel jobs, `runtime.w_jobs()` if `0`
	allocator mem.Allocator
}

alias WorkFn = fn (data &void, job_num int)

// run_queued calls `work(data, job_num)` for all `job_num` in `0..count` on a maximum of `jobs` threads.
// If `jobs` are `0` `runtime.w_jobs()` will be used.
// run_queued returns when all work functions has returned.
fn run_queued(count int, jobs int, work WorkFn, data &void) {
	if count == 0 {
		return
	}
	todo := chan int{cap: count}
	for job_num in 0..count {
		todo <- job_num
	}
	todo.close()
	n := if jobs > 0 { jobs } else { runtime.w_jobs() }
	if n > count {
		n = count
	}
	threads := []thread{cap: n}
	for _ in 0..n {
		threads << spawn queue_worker(todo, work, data)
	}
	threads.wait()
	threads.free()
}

fn queue_worker(todo chan int, work WorkFn, data &void) {
	for {
		job_num :: <-todo or { -1 }
		if job_num < 0 {
			break
		}
		work(data, job_num)
	}
}

fn is_verbose() bool {
	return (os.getenv('W_JOBS_VERBOSE', context.temp_allocator) or { '' }) != ''
}

struct Session {
	cmds       []string
	results    []os.Result // NOTE: output is allocated via `mem.default_allocator()` in each worker
	is_verbose bool
}

fn execute_one(data &void, i int) {
	s := &Session(data)
	if s.is_verbose {
		eprintln('[INFO] running `${s.cmds[i]}`'@temp)
	}
	// NOTE: the command runs on a another thread so passing an arena allocator here is not thread safe
	s.results[i] = os.execute(s.cmds[i], mem.default_allocator())
}

// execute runs every command in `cmds` via `os.execute` and returns the results in the order of `cmds`.
// NOTE: *output* of the results is allocated via `config.allocator`.
pub fn execute(cmds []string, config Config) []os.Result {
	a :: __pick_allocator(config.allocator, context.@allocator)
	s := Session{
		cmds:       cmds
		results:    []os.Result{len: cmds.len}
		is_verbose: is_verbose()
	}
	run_queued(cmds.len, config.jobs, execute_one, &s)
	results := []os.Result{len: cmds.len, @allocator: a}
	for i, res in s.results {
		results[i] = os.Result{
			exit_code: res.exit_code
			output:    res.output.clone(a)
		}
		mem.default_allocator().free(res.output.str)
	}
	s.results.free()
	return results
}

pub struct Job {
	args    []string // [0] = command + [1...] arguments, see `os.run`
	env     #[string]string // env changes for command
	message string // print, not empty, to STDOUT *before* command runs
}

struct JobSession {
	jobs       []Job
	results    []os.RunResult // NOTE: output is allocated via `mem.default_allocator()` in each worker
	is_verbose bool
}

fn run_one(data &void, i int) {
	s := &JobSession(data)
	job :: s.jobs[i]
	if job.message != '' {
		println(job.message)
	}
	if s.is_verbose {
		eprintln('[INFO] running `${command_line(job.args)}`'@temp)
	}
	// NOTE: the command runs on a another thread so passing an arena allocator here is not thread safe
	s.results[i] = os.run(job.args, env: job.env, allocator: mem.default_allocator())
}

// command_line returns quoted `args` as one line.
fn command_line(args []string) string {
	a :: context.temp_allocator
	parts := []string{cap: args.len, @allocator: a}
	for arg in args {
		is_plain := arg != ''
		for c in arg {
			if !(c.is_letter() || c.is_digit() || c in [`-`, `_`, `.`, `/`, `=`, `:`, `,`, `+`, `@`, `%`]) {
				is_plain = false
				break
			}
		}
		parts << if is_plain { arg } else { os.quoted_path(arg, a) }
	}
	return parts.join(' ', a)
}

// run runs, and returns results, in order, all `jobs` via `os.run`.
// NOTE: *output* of the results is allocated via `config.Allocator`.
pub fn run(jobs []Job, config Config) []os.RunResult {
	a :: __pick_allocator(config.allocator, context.@allocator)
	s := JobSession{
		jobs:       jobs
		results:    []os.RunResult{len: jobs.len}
		is_verbose: is_verbose()
	}
	run_queued(jobs.len, config.jobs, run_one, &s)
	results := []os.RunResult{len: jobs.len, @allocator: a}
	for i, res in s.results {
		results[i] = os.RunResult{
			exit_code: res.exit_code
			output:    res.output.clone(a)
			timed_out: res.timed_out
		}
		mem.default_allocator().free(res.output.str)
	}
	s.results.free()
	return results
}
