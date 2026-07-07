// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import json
import runtime
import w
import w.code
import w.util
import w.vm
import w.wbc

const c_num_workers = runtime.nr_cpus()

const cases = [
	'1',
	'true',
	'false',
	"println('hello')",
	'a := [1, 2, 3]
println(a)
a << 4
println(a)
assert a.len == 4',
	'fn add(a int, b int) int { return a + b }
println(add(40, 2))',
	'fn fact(n int) int {
  if n <= 1 { return 1 }
  return n * fact(n - 1)
}
println(fact(6))
assert fact(6) == 720',
	'struct Point { x int; y int }
p := Point{x: 3, y: 4}
println(p.x + p.y)',
	'enum Color { red; green; blue }
c := Color.green
println(c)',
	"\$import os\nos.puts(c'hello from W via puts!')",
	'a := [3]int{10, 20, 30}
println(a[0])',
	'union UU { i int; f f64 }
u := UU{i: 42}
println(u)',
	'arr :: [3]int{10, 20, 30}
println(arr[0])',
	'union UU { i int; f f64 }
u :: UU{i: 42}
println(u)',
]

fn run_direct(id string, src string) !(vm.Result, string) {
	tmpfile := os.temp_dir() + '/wbc_test_${id}_direct.w'
	os.write_file(tmpfile, src)!
	defer { os.rm(tmpfile) or {} }
	w_in := w.Input{
		source: tmpfile
		type:   .file
	}
	mut r, mut v, _ := code.interpret(input: w_in, parallel: false, vm_config: vm.Config{})!
	// TODO: make config param options for setting when we explicitly want a clone:
	// `wstring_to_vstring` returns a V string, that currently piggy-backs on the W strings struct's memory owned by the
	// VM's Memory (for speed reasons) which is freed on `VM.shutdown()` if compiled with (`-gc none`).
	// The cloning should only occur for shit cases like this...
	last := v.stack_last_popped().string().clone()
	v.shutdown()
	return r, last
}

fn run_via_wbc(id string, src string) !(vm.Result, string) {
	tmpfile := os.temp_dir() + '/wbc_test_${id}_via.w'
	os.write_file(tmpfile, src)!
	defer { os.rm(tmpfile) or {} }
	w_in := w.Input{
		source: tmpfile
		type:   .file
	}
	bytes := code.save(input: w_in, parallel: false, vm_config: vm.Config{})!
	mut r, mut v := code.run_loaded(bytes, vm.Config{})!
	// TODO: make config param options for setting when we explicitly want a clone:
	// `wstring_to_vstring` returns a V string, that currently piggy-backs on the W strings struct's memory owned by the
	// VM's Memory (for speed reasons) which is freed on `VM.shutdown()` if compiled with (`-gc none`).
	// The cloning should only occur for shit cases like this...
	last := v.stack_last_popped().string().clone()
	v.shutdown()
	return r, last
}

struct CaseResult {
	idx int
	err string
}

fn case_worker(jobs_ch chan int, results_ch chan CaseResult) {
	for {
		idx := <-jobs_ch or { break }
		src := cases[idx]
		direct_r, direct_top := run_direct('case${idx}', src) or {
			results_ch <- CaseResult{idx, 'case ${idx} direct failed: ${err.msg()}\nsrc: ${src}'}
			continue
		}
		via_r, via_top := run_via_wbc('case${idx}', src) or {
			results_ch <- CaseResult{idx, 'case ${idx} via_wbc failed: ${err.msg()}\nsrc: ${src}'}
			continue
		}
		e := if direct_r != via_r {
			'case ${idx} result differs: ${direct_r} vs ${via_r}'
		} else if direct_top != via_top {
			'case ${idx} top-of-stack differs:\nDIRECT: ${direct_top}\nLOADED: ${via_top}'
		} else {
			''
		}
		results_ch <- CaseResult{idx, e}
	}
}

fn test_save_and_load_all_cases() {
	mut failures := []string{}
	$if gcboehm ? {
		jobs_ch := chan int{cap: cases.len}
		results_ch := chan CaseResult{cap: cases.len}
		num_workers := if cases.len < c_num_workers { cases.len } else { c_num_workers }
		mut threads := []thread{}
		for _ in 0 .. num_workers {
			threads << spawn case_worker(jobs_ch, results_ch)
		}
		for i in 0 .. cases.len {
			jobs_ch <- i
		}
		jobs_ch.close()

		for _ in 0 .. cases.len {
			res := <-results_ch
			if res.err != '' {
				failures << res.err
			}
		}
		threads.wait()
	} $else {
		// NOTE: `-gc none` run each case in it's own forked process so the OS reclaims memory.
		// Currently (20260618) the V implementation of the compile/VM pipeline leaks enough memory with `-gc none` to make
		// running tests in parallel in the same process not feasible
		results := util.fork_jobs(cases.len, c_num_workers, 'wbc_case', fn (i int) string {
			res := run_case(i)
			return if res.err == '' { 'OK' } else { res.err }
		})
		for i, r in results {
			if r == '' {
				failures << 'case ${i} produced no result (child crashed?)'
			} else if r != 'OK' {
				failures << r
			}
		}
	}

	if failures.len > 0 {
		for f in failures {
			eprintln(f)
		}
		assert false, '${failures.len} case(s) failed'
	}
}

fn run_case(idx int) CaseResult {
	src := cases[idx]
	direct_r, direct_top := run_direct('case${idx}', src) or {
		return CaseResult{idx, 'case ${idx} direct failed: ${err.msg()}\nsrc: ${src}'}
	}
	via_r, via_top := run_via_wbc('case${idx}', src) or {
		return CaseResult{idx, 'case ${idx} via_wbc failed: ${err.msg()}\nsrc: ${src}'}
	}
	e := if direct_r != via_r {
		'case ${idx} result differs: ${direct_r} vs ${via_r}'
	} else if direct_top != via_top {
		'case ${idx} top-of-stack differs:\nDIRECT: ${direct_top}\nLOADED: ${via_top}'
	} else {
		''
	}
	return CaseResult{idx, e}
}

fn test_magic_mismatch() {
	bad := []u8{len: 64, init: u8(0)}
	mut memory := &vm.Memory{}
	if _ := wbc.load(bad, mut memory) {
		assert false, 'expected error on bad magic'
	}
}

const c_project_root = os.real_path(os.join_path(@DIR, '..', '..'))

const c_walker_dirs = [
	os.join_path(c_project_root, 'tests'),
	os.join_path(c_project_root, 'examples'),
]

// TODO: look further into these...
const wbc_save_and_load_ignore = [
	// `code.compile` segfaults:
	'tests/parser/long_if_else_group_logic_stmt.w',
	// `code.compile` panics:
	'tests/vm/test_modules/testimportenummod/testimportenummod.w',
	'tests/vm/enum/import_relative_enum_script.w',
	'tests/vm/enum/import_relative_enum_fn_main.w',
	'tests/vm/enum/import_enum_inline_call_arg.w',
	'tests/vm/enum/import_enum_qualified_value.w',
	'tests/vm/enum/import_enum_method_caller.w',
]

const wbc_run_ignore = [
	// Infinite loops
	'tests/parser/for_infinite_stmt.w',
	'tests/parser/for_infinite_stmt_2.w',
	// examples that run forever until e.g the window is closed:
	'examples/sdl/sdl_brick_breaker.w',
	'examples/sdl/sdl_chiptune.w',
	'examples/sdl/sdl_render_rect.w',
	'examples/sdl/sdl_window.w',
	'examples/sdl/sdl_window_works_via_import.w',
	// `exit(N)` programs:
	'tests/cmd/exit/exit_0.w',
	'tests/cmd/exit/exit_1.w',
	'tests/cmd/exit/exit_2.w',
	'tests/cmd/exit/exit_42.w',
	'tests/cmd/exit/exit_print_then_exit.w',
	// `panic(...)` programs:
	'tests/cmd/wlang/errors/arena_out_of_memory.w',
]

const wbc_compile_fail_expected = [
	'examples/sdl/sdl_compile_time_invaders.w', // The comptime `$run` emits `$error('MISSION FAILED...')`...
]

const wbc_run_error_expected = [
	// Intentional runtime error output tests:
	'tests/cmd/wlang/errors/assert_comparison.w',
	'tests/cmd/wlang/errors/assert_false.w',
	'tests/cmd/wlang/errors/assert_non_bool.w',
	'tests/cmd/wlang/errors/assert_fail_in_called_fn.w',
	'tests/cmd/wlang/errors/ffi_user_lib_not_found.w',
	'tests/cmd/wlang/errors_backtrace/assert_nested.w',
	'tests/cmd/wlang/errors_backtrace/assert_in_fn.w',
	'tests/cmd/wlang/errors_backtrace/assert_false.w',
	// Parser that exercise invalid W constructs
	'tests/parser/struct_instance_method_call.w',
	'tests/parser/struct_instance_direct_method_call.w',
	'tests/parser/struct_instance_method_call_as_var.w',
	// Formatter that exercise invalid W constructs
	'tests/fmt/comment/comment_hell.w',
]

const wbc_compile_defines = {
	// Exit faster:
	'examples/sdl/sdl_compile_time_invaders.w':      {
		'timeout':       '0.2'
		'result_splash': '0.1'
	}
	'examples/sdl/sdl_comptime_click_game_result.w': {
		'deadline': '0.2'
	}
	'tests/leak/leak_sdl_gameplay.w':                {
		'auto_quit': '0.2'
	}
}

// These initialize an SDL/OpenGL graphics context one way or another and crashes if run in
// parallel/worker threads/other than main thread...
const wbc_serial_only = [
	'examples/sdl/sdl_compile_time_invaders.w',
	'examples/sdl/sdl_comptime_click_game_result.w',
	'tests/leak/leak_sdl_gameplay.w',
]

struct FileJob {
	rel  string
	file string
}

struct FileResult {
	rel                     string
	save_failure            string
	load_failure            string
	run_failure             string
	unexpected_compile_pass bool
	unexpected_run_pass     bool
	skipped_compile         bool
	skipped_run             bool
	expected_compile_fail   bool
	expected_run_error      bool
	tested_save             bool
	tested_run              bool
}

fn wbc_file_worker(jobs_ch chan FileJob, results_ch chan FileResult) {
	for {
		job := <-jobs_ch or { break }
		results_ch <- process_wbc_file(job)
	}
}

fn process_wbc_file(job FileJob) FileResult {
	rel := job.rel
	w_in := w.Input{
		source: job.file
		type:   .file
	}
	$if trace_wbc_walker ? {
		eprintln('[wbc walker] ${rel}')
	}
	defines := if rel in wbc_compile_defines {
		wbc_compile_defines[rel].clone()
	} else {
		map[string]string{}
	}
	expects_compile_fail := rel in wbc_compile_fail_expected
	closure, mut facts, mut memory := code.compile(
		input:     w_in
		parallel:  false
		defines:   defines
		vm_config: vm.Config{
			std: w.Std.err
		}
	) or {
		if expects_compile_fail {
			return FileResult{
				rel:                   rel
				expected_compile_fail: true
			}
		}
		return FileResult{
			rel:             rel
			skipped_compile: true
		}
	}
	if expects_compile_fail {
		return FileResult{
			rel:                     rel
			unexpected_compile_pass: true
		}
	}
	bytes := wbc.save(closure, facts.code.has_context, memory) or {
		memory.shutdown()
		facts.free()
		return FileResult{
			rel:          rel
			save_failure: '${rel}\n    ${err.msg()}'
		}
	}
	memory.shutdown()
	facts.free()
	mut load_mem := &vm.Memory{}
	_ := wbc.load(bytes, mut load_mem) or {
		load_mem.shutdown()
		return FileResult{
			rel:          rel
			load_failure: '${rel}\n    ${err.msg()}'
		}
	}
	load_mem.shutdown()

	if rel in wbc_run_ignore {
		return FileResult{
			rel:         rel
			tested_save: true
			skipped_run: true
		}
	}
	expects_run_error := rel in wbc_run_error_expected
	res, mut v := code.run_loaded(bytes, vm.Config{
		std: w.Std.err
	}) or {
		// run_loaded itself errored (host-level: load/top-level call failure).
		if expects_run_error {
			return FileResult{
				rel:                rel
				tested_save:        true
				expected_run_error: true
			}
		}
		return FileResult{
			rel:         rel
			tested_save: true
			run_failure: '${rel}\n    ${err.msg()}'
		}
	}
	run_errs := v.errors.map(it.text).join('\n    ')
	v.shutdown()
	errored := res != .ok || run_errs != ''
	if expects_run_error {
		if errored {
			return FileResult{
				rel:                rel
				tested_save:        true
				expected_run_error: true
			}
		}
		return FileResult{
			rel:                 rel
			tested_save:         true
			unexpected_run_pass: true
		}
	}
	if errored {
		return FileResult{
			rel:         rel
			tested_save: true
			run_failure: '${rel}\n    run ended with ${res}: ${run_errs}'
		}
	}
	return FileResult{
		rel:         rel
		tested_save: true
		tested_run:  true
	}
}

// forked_file_results runs each job's process_wbc_file in its own forked child (max `parallel`
// concurrent) and decodes the JSON results back; a crashed child becomes a run failure.
fn forked_file_results(jobs []FileJob, tag string, parallel int) []FileResult {
	outs := util.fork_jobs(jobs.len, parallel, tag, fn [jobs] (i int) string {
		return json.encode(process_wbc_file(jobs[i]))
	})
	mut results := []FileResult{cap: jobs.len}
	for i, s in outs {
		if s == '' {
			results << FileResult{
				rel:         jobs[i].rel
				run_failure: '${jobs[i].rel}\n    child produced no result (crashed?)'
			}
			continue
		}
		results << json.decode(FileResult, s) or {
			FileResult{
				rel:         jobs[i].rel
				run_failure: '${jobs[i].rel}\n    bad result: ${err.msg()}'
			}
		}
	}
	return results
}

fn test_wbc_save_and_load_all_w_files() {
	mut files := []string{}
	for dir in c_walker_dirs {
		files << os.walk_ext(dir, '.w')
	}
	assert files.len > 0

	mut skipped_filename := 0
	mut skipped_ignore := 0
	mut jobs := []FileJob{}
	mut serial_jobs := []FileJob{}
	for file in files {
		rel := file[c_project_root.len + 1..]
		base := os.base(file)
		if base.starts_with('error_') {
			skipped_filename++
			continue
		}
		if rel in wbc_save_and_load_ignore {
			skipped_ignore++
			continue
		}
		job := FileJob{
			rel:  rel
			file: file
		}
		if rel in wbc_serial_only {
			serial_jobs << job
		} else {
			jobs << job
		}
	}

	mut save_failures := []string{}
	mut load_failures := []string{}
	mut run_failures := []string{}
	mut unexpected_compile_passes := []string{}
	mut unexpected_run_passes := []string{}
	mut skipped_compile := 0
	mut skipped_run := 0
	mut expected_compile_fails := 0
	mut expected_run_errors := 0
	mut tested_save := 0
	mut tested_run := 0

	mut results := []FileResult{}
	$if gcboehm ? {
		jobs_ch := chan FileJob{cap: jobs.len + 1}
		results_ch := chan FileResult{cap: jobs.len + 1}
		num_workers := if jobs.len < c_num_workers { jobs.len } else { c_num_workers }
		mut threads := []thread{}
		for _ in 0 .. num_workers {
			threads << spawn wbc_file_worker(jobs_ch, results_ch)
		}
		for job in jobs {
			jobs_ch <- job
		}
		jobs_ch.close()

		for _ in 0 .. jobs.len {
			results << <-results_ch
		}
		threads.wait()

		for job in serial_jobs {
			results << process_wbc_file(job)
		}
	} $else {
		// `-gc none`: run each file in its own forked process so the OS reclaims its memory.
		// Serial-only (SDL/GL) files run one process at a time.
		results << forked_file_results(jobs, 'wbc_file', c_num_workers)
		results << forked_file_results(serial_jobs, 'wbc_serial', 1)
	}

	for res in results {
		if res.save_failure != '' {
			save_failures << res.save_failure
		}
		if res.load_failure != '' {
			load_failures << res.load_failure
		}
		if res.run_failure != '' {
			run_failures << res.run_failure
		}
		if res.unexpected_compile_pass {
			unexpected_compile_passes << res.rel
		}
		if res.unexpected_run_pass {
			unexpected_run_passes << res.rel
		}
		if res.skipped_compile {
			skipped_compile++
		}
		if res.skipped_run {
			skipped_run++
		}
		if res.expected_compile_fail {
			expected_compile_fails++
		}
		if res.expected_run_error {
			expected_run_errors++
		}
		if res.tested_save {
			tested_save++
		}
		if res.tested_run {
			tested_run++
		}
	}

	eprintln('[wbc save_and_load] tested_save=${tested_save}, tested_run=${tested_run}, skipped_compile=${skipped_compile}, skipped_filename=${skipped_filename}, ignored=${skipped_ignore}, skipped_run=${skipped_run}, expected_compile_fails=${expected_compile_fails}, expected_run_errors=${expected_run_errors}, save_failures=${save_failures.len}, load_failures=${load_failures.len}, run_failures=${run_failures.len}, unexpected_compile_passes=${unexpected_compile_passes.len}, unexpected_run_passes=${unexpected_run_passes.len}')

	if save_failures.len > 0 {
		eprintln('--- wbc SAVE failures ---')
		for f in save_failures {
			eprintln(f)
		}
	}
	if load_failures.len > 0 {
		eprintln('--- wbc LOAD failures ---')
		for f in load_failures {
			eprintln(f)
		}
	}
	if run_failures.len > 0 {
		eprintln('--- wbc RUN failures ---')
		for f in run_failures {
			eprintln(f)
		}
	}
	if unexpected_compile_passes.len > 0 {
		eprintln('--- UNEXPECTED compile-pass (remove from wbc_compile_fail_expected):')
		for f in unexpected_compile_passes {
			eprintln('  ${f}')
		}
	}
	if unexpected_run_passes.len > 0 {
		eprintln('--- UNEXPECTED clean run (remove from wbc_run_error_expected):')
		for f in unexpected_run_passes {
			eprintln('  ${f}')
		}
	}

	assert save_failures.len == 0, 'wbc save failed on ${save_failures.len} files (see above)'
	assert load_failures.len == 0, 'wbc load failed on ${load_failures.len} files (see above)'
	assert run_failures.len == 0, 'wbc run failed on ${run_failures.len} files (see above)'
	assert unexpected_compile_passes.len == 0, '${unexpected_compile_passes.len} file(s) in wbc_compile_fail_expected compiled cleanly (see above)'
	assert unexpected_run_passes.len == 0, '${unexpected_run_passes.len} file(s) in wbc_run_error_expected ran cleanly (see above)'
	assert expected_compile_fails == wbc_compile_fail_expected.len, 'expected ${wbc_compile_fail_expected.len} compile fails but observed ${expected_compile_fails}. Did the walker miss a file?'
	assert expected_run_errors == wbc_run_error_expected.len, 'expected ${wbc_run_error_expected.len} run errors but observed ${expected_run_errors}. Did the walker miss a file?'
}
