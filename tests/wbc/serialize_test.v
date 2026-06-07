// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import time
import rand
import w
import w.code
import w.vm
import w.wbc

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

fn run_direct(src string) !(vm.Result, string) {
	tmpfile := os.temp_dir() + '/wbc_test_${unique_id()}_direct.w'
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

fn run_via_wbc(src string) !(vm.Result, string) {
	tmpfile := os.temp_dir() + '/wbc_test_${unique_id()}_via.w'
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

fn unique_id() string {
	return '${time.now().unix_nano()}_${rand.intn(1000000) or { 0 }}'
}

fn test_save_and_load_all_cases() {
	for i, src in cases {
		direct_r, direct_top := run_direct(src) or {
			panic('case ${i} direct failed: ${err.msg()}\nsrc: ${src}')
		}
		via_r, via_top := run_via_wbc(src) or {
			panic('case ${i} via_wbc failed: ${err.msg()}\nsrc: ${src}')
		}
		assert direct_r == via_r, 'case ${i} result differs: ${direct_r} vs ${via_r}'
		assert direct_top == via_top, 'case ${i} top-of-stack differs:\nDIRECT: ${direct_top}\nLOADED: ${via_top}'
	}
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
	'tests/vm/enum/testimportenummod/testimportenummod.w',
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
]

const wbc_compile_fail_expected = [
	'examples/sdl/sdl_compile_time_invaders.w', // The comptime `$run` emits `$error('MISSION FAILED...')`...
]

const wbc_compile_defines = {
	// Exit faster:
	'examples/sdl/sdl_compile_time_invaders.w':      {
		'timeout': '0.5'
	}
	'examples/sdl/sdl_comptime_click_game_result.w': {
		'deadline': '0.5'
	}
}

fn test_wbc_save_and_load_all_w_files() {
	mut files := []string{}
	for dir in c_walker_dirs {
		files << os.walk_ext(dir, '.w')
	}
	assert files.len > 0

	mut save_failures := []string{}
	mut load_failures := []string{}
	mut run_failures := []string{}
	mut unexpected_compile_passes := []string{}
	mut skipped_compile := 0
	mut skipped_filename := 0
	mut skipped_ignore := 0
	mut skipped_run := 0
	mut expected_compile_fails := 0
	mut tested_save := 0
	mut tested_run := 0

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

		w_in := w.Input{
			source: file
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
		closure, facts, memory := code.compile(
			input:     w_in
			parallel:  false
			defines:   defines
			vm_config: vm.Config{
				std: w.Std.err
			}
		) or {
			if expects_compile_fail {
				expected_compile_fails++
			} else {
				skipped_compile++
			}
			continue
		}
		if expects_compile_fail {
			unexpected_compile_passes << rel
			continue
		}
		bytes := wbc.save(closure, facts.code.has_context, memory) or {
			save_failures << '${rel}\n    ${err.msg()}'
			continue
		}
		mut load_mem := &vm.Memory{}
		_ := wbc.load(bytes, mut load_mem) or {
			load_failures << '${rel}\n    ${err.msg()}'
			continue
		}
		tested_save++

		if rel in wbc_run_ignore {
			skipped_run++
			continue
		}
		_, mut v := code.run_loaded(bytes, vm.Config{
			std: w.Std.err
		}) or {
			run_failures << '${rel}\n    ${err.msg()}'
			continue
		}
		v.shutdown()
		tested_run++
	}

	eprintln('[wbc save_and_load] tested_save=${tested_save}, tested_run=${tested_run}, skipped_compile=${skipped_compile}, skipped_filename=${skipped_filename}, ignored=${skipped_ignore}, skipped_run=${skipped_run}, expected_compile_fails=${expected_compile_fails}, save_failures=${save_failures.len}, load_failures=${load_failures.len}, run_failures=${run_failures.len}, unexpected_compile_passes=${unexpected_compile_passes.len}')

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

	assert save_failures.len == 0, 'wbc save failed on ${save_failures.len} files (see above)'
	assert load_failures.len == 0, 'wbc load failed on ${load_failures.len} files (see above)'
	assert run_failures.len == 0, 'wbc run failed on ${run_failures.len} files (see above)'
	assert unexpected_compile_passes.len == 0, '${unexpected_compile_passes.len} file(s) in wbc_compile_fail_expected compiled cleanly (see above)'
	assert expected_compile_fails == wbc_compile_fail_expected.len, 'expected ${wbc_compile_fail_expected.len} compile fails but observed ${expected_compile_fails}. Did the walker miss a file?'
}
