// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module util

import time

fn test_run_jobs_parallel_success() {
	jobs := [
		ShellJob{
			cmd: ['true']
		},
		ShellJob{
			cmd: ['true']
		},
		ShellJob{
			cmd: ['true']
		},
	]
	run_jobs(jobs) or { assert false, 'parallel jobs should succeed: ${err}' }
}

fn test_run_jobs_sequential_success() {
	jobs := [
		ShellJob{
			cmd: ['true']
		},
		ShellJob{
			cmd: ['true']
		},
		ShellJob{
			cmd: ['true']
		},
	]
	run_jobs(jobs, parallel: false) or { assert false, 'sequential jobs should succeed: ${err}' }
}

fn test_run_jobs_parallel_propagates_failure() {
	jobs := [
		ShellJob{
			cmd: ['true']
		},
		ShellJob{
			cmd: ['false']
		},
	]
	run_jobs(jobs) or {
		assert err.msg().contains('failed with return code')
		return
	}
	assert false, 'expected an error from the failing job'
}

fn test_run_jobs_sequential_propagates_failure() {
	jobs := [
		ShellJob{
			cmd: ['true']
		},
		ShellJob{
			cmd: ['false']
		},
	]
	run_jobs(jobs, parallel: false) or {
		assert err.msg().contains('failed with return code')
		return
	}
	assert false, 'expected an error from the failing job'
}

fn test_run_jobs_parallel_is_faster_than_sequential() {
	jobs := [
		ShellJob{
			cmd: ['sleep', '0.3']
		},
		ShellJob{
			cmd: ['sleep', '0.3']
		},
		ShellJob{
			cmd: ['sleep', '0.3']
		},
	]
	sw_par := time.now()
	run_jobs(jobs) or { assert false, 'parallel sleep jobs failed: ${err}' }
	par_elapsed := time.since(sw_par)

	sw_seq := time.now()
	run_jobs(jobs, parallel: false) or { assert false, 'sequential sleep jobs failed: ${err}' }
	seq_elapsed := time.since(sw_seq)

	assert par_elapsed < seq_elapsed, 'parallel ${par_elapsed} should be faster than sequential ${seq_elapsed}'
}
