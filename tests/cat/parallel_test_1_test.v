// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import time
import w
import w.code

const c_test_root = os.join_path(os.real_path(@DIR), 'parallel_test_1')

fn test_parallel_pre_parse() {
	main_file := os.join_path(c_test_root, 'main.w')
	input := w.Input{
		source: main_file
		type:   .file
	}

	mut sw := time.new_stopwatch()

	r_par, _, _ := code.interpret(input: input, parallel: true) or {
		assert false, 'parallel=true: ${err.msg()}'
		return
	}
	assert r_par == .ok
	par_elapsed := sw.elapsed()

	sw.restart()

	r_seq, _, _ := code.interpret(input: input, parallel: false) or {
		assert false, 'parallel=false: ${err.msg()}'
		return
	}
	assert r_seq == .ok
	seq_elapsed := sw.elapsed()

	// TODO: construct, when more heavy modules and code is available, an assert that will show that parallel
	// is actually faster when the workload is higher (OS thread spawning is expensive), right now sequential parsing beats it LOL
	eprintln('[timing] parallel=${par_elapsed.microseconds()}µs  sequential=${seq_elapsed.microseconds()}µs  speedup=${seq_elapsed.microseconds() * 100 / (
		par_elapsed.microseconds() + 1)}%')
}
