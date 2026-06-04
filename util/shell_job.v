// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module util

import os
import sync.pool

@[flag]
pub enum Std {
	out
	err
}

pub struct ShellJobOutput {
pub:
	std_out string
	std_err string
}

@[params]
pub struct ShellJobOptions {
pub:
	parallel bool = true
	debug    bool
	std      Std = Std.zero()
}

pub type ShellJobCallback = fn (user_data voidptr) !

pub struct ShellJob {
pub:
	output    ShellJobOutput
	cmd       []string
	env       map[string]string
	callback  ?ShellJobCallback
	user_data voidptr
}

pub struct ShellJobResult {
pub:
	job    ShellJob
	result os.Result
}

// run_jobs runs all `jobs` jobs either in `parallel` or one after another.
pub fn run_jobs(jobs []ShellJob, opts ShellJobOptions) ! {
	if opts.parallel {
		mut pp := pool.new_pool_processor(callback: async_run)
		pp.work_on_items(jobs)
		for job_res in pp.get_results[ShellJobResult]() {
			print_cmd(job_res.job.cmd, opts)
			if job_res.result.exit_code != 0 {
				label := if job_res.job.cmd.len > 0 { job_res.job.cmd[0] } else { 'callback' }
				return error('${label} failed with return code ${job_res.result.exit_code}:\n${job_res.result.output}')
			}
			if opts.std.has(.out) {
				println('${job_res.result.output}')
			} else if opts.std.has(.err) {
				eprintln('${job_res.result.output}')
			}
		}
	} else {
		for job in jobs {
			print_cmd(job.cmd, opts)
			job_res := sync_run(job)
			if job_res.result.exit_code != 0 {
				label := if job_res.job.cmd.len > 0 { job_res.job.cmd[0] } else { 'callback' }
				return error('${label} failed with return code ${job_res.result.exit_code}:\n${job_res.result.output}')
			}
			if opts.std.has(.out) {
				println('${job_res.result.output}')
			} else if opts.std.has(.err) {
				eprintln('${job_res.result.output}')
			}
		}
	}
}

// async_run runs all the ShellJobs in `pp` asynchronously.
fn async_run(mut pp pool.PoolProcessor, idx int, wid int) &ShellJobResult {
	job := pp.get_item[ShellJob](idx)
	return sync_run(job)
}

// sync_run runs the `job` ShellJob.
// `callback` is called if set on `job`, otherwise `cmd` is executed via `os.execute`.
fn sync_run(job ShellJob) &ShellJobResult {
	for key, value in job.env {
		os.setenv(key, value, true)
	}
	if job.output.std_out != '' {
		println(job.output.std_out)
	}
	if job.output.std_err != '' {
		eprintln(job.output.std_err)
	}
	if cb := job.callback {
		cb(job.user_data) or {
			return &ShellJobResult{
				job:    job
				result: os.Result{
					exit_code: 1
					output:    err.msg()
				}
			}
		}
		return &ShellJobResult{
			job: job
		}
	}
	res := run(job.cmd)
	return &ShellJobResult{
		job:    job
		result: res
	}
}

// print_cmd prints information about the `args` based on the `opts` provided.
fn print_cmd(args []string, opts ShellJobOptions) {
	if args.len > 0 && opts.debug {
		cmd_short := args[0].all_after_last(os.path_separator)
		if opts.std.has(.out) {
			output := 'Running "${cmd_short}" directory: "${os.getwd()}" "${args.join(' ')}"'
			println(output)
		} else if opts.std.has(.err) {
			output := 'Running "${cmd_short}" directory: "${os.getwd()}" "${args.join(' ')}"'
			eprintln(output)
		}
	}
}

fn run(args []string) os.Result {
	res := os.execute(args.join(' '))
	if res.exit_code < 0 {
		return os.Result{1, ''}
	}
	return res
}
