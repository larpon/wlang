// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.util.jobs

pub alias Job = jobs.Job

@[params]
pub struct JobsConfig {
	parallel  bool = true // run what can be run in parallel
	verbosity int
	allocator mem.Allocator
}

// run_jobs runs all `jobs` either in parallel or one after another and returns an error with the output of the first failed job.
pub fn run_jobs(all []Job, config JobsConfig) ! {
	a :: __pick_allocator(config.allocator, context.@allocator)
	if all.len == 0 {
		return
	}
	for job in all {
		print_command(job.args, config.verbosity, []string{})
	}
	results := jobs.run(all, jobs: if config.parallel { 0 } else { 1 }, allocator: a)
	for i, res in results {
		if res.exit_code != 0 {
			return error('`${command_line(all[i].args, []string{}, a)}` failed with exit code ${res.exit_code}:\n${res.output}'@error)
		}
		if config.verbosity > 2 && res.output != '' {
			println(res.output)
		}
	}
}
