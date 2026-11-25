// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Test for running through as many `.w` files as possible in `tests/` and `examples/`
// and for each file run it on the W software VM either directly and/or through `.wbc` bytes + compare their output.
//
// To avoid exhausting process memory we use a helper `testdata/wbc_run.w` so we can spawn multiple OS processes.
$test {
	backends: c // TODO: too slow for the VM and for the `jit` backend, which runs the parallel jobs of `spawn` one at a time
}

$import mem
$import os
$import w.exe
$import w.test.defines
$import w.util.jobs

c_dirs :: [3]string{'tests', 'examples', 'modules/gfx'}

// NOTE: we skip some files primarily due to this test being about the W software VM + VM bytecode format.
// So in general, programs/files that import and build W programatically is currently too much/slow for the VM itself
// to build ("VM building VM"-situations)

c_skip :: [26]string{
	'tests/cat/comptime_backend_c_test.w', // imports/loads compiler/parts + run `testdata/comptime_backend_run.w`
	'tests/cat/testdata/comptime_backend_run.w', // imports/loads compiler/parts
	'tests/common/compile_filter_test.w', // imports/loads compiler/parts
	'tests/errors/errors_test.w', // imports/loads compiler/parts + run `wlang` on all `tests/errors` files
	'tests/types/types_alias_ref_types_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_cast_expr_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_function_and_method_types_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_import_types_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_load_types_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_primitive_types_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_string_type_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_struct_types_facts_test.w', // imports/loads compiler/parts
	'tests/types/types_top_level_reverse_order_var_ref_chain_facts_test.w', // imports/loads compiler/parts
	'tests/iostream/iostream_test.w', // imports/loads compiler/parts + run `.wbc` streams via VM
	'tests/leak/leak_str_join_test.w', // runs slower ASan / leak tests
	'tests/leak/vm_gc_none_leak_1_test.w', // imports/loads compiler/parts + runs W VM pipeline
	'tests/leak/vm_gc_none_leak_2_test.w', // imports/loads compiler/parts + runs W VM pipeline
	'modules/gfx/tests/compile_time_invaders_test.w', // runs `wlang` on a `gfx` example
	'tests/sdl/sdl_window_open_linux_test.w', // imports/loads compiler/parts + opens an SDL window
	'tests/unused/unused_test.w', // imports/loads compiler/parts
	'modules/gfx/tests/backend_dx_test.w', // builds `wlang` and runs the `gfx` DirectX examples
	'modules/gfx/tests/backend_gl_test.w', // builds `wlang` and runs the `gfx` OpenGL examples
	'modules/gfx/tests/backend_vk_test.w', // builds `wlang` and runs the `gfx` Vulkan examples
	'modules/gfx/tests/backend_webgpu_test.w', // builds `wlang` and runs the `gfx` WebGPU examples
	'modules/gfx/tests/window_x11_test.w', // builds `wlang`, starts an X server on `:97` and runs the `gfx` X11 examples
	'modules/gfx/tests/public_api_test.w', // builds `wlang` and runs it for all `gfx` backends and window layers
}

c_skip_prefixes :: [4]string{
	'tests/wbc/', // skips this test to avoid infinite recursion...
	'tests/cmd/cmd_', // tests that build `wlang` or the W commands and run them
	'tests/c/', // C backend only programs (real OS threads)
	'tests/wtest/', // builds `wlang` and runs `wlang test`
}

// c_exit_code_only checks exit codes only because output differs (memory addresses, thread ids, timings, etc.)
c_exit_code_only :: [6]string{
	'tests/common/memory_malloc.w',
	'tests/common/memory_malloc_and_free.w',
	'tests/common/memory_malloc_and_free_in_main_test.w',
	'tests/common/memory_malloc_sleep_free.w',
	'tests/common/pointer_deref_triple_pointer_type_in_fn_test.w',
	'examples/introduction/09_threads.w',
}

// c_compile_only for files that should only be compiled, saved and loaded - but NOT run
c_compile_only :: [3]string{
	// infinite loops
	'tests/parser/for_infinite_stmt.w',
	'tests/parser/for_infinite_stmt_2.w',
	// run `wlang` on many files in `tests/*`
	'tests/common/common_test.w',
}

struct FileRuns {
	file   string
	direct string // command running `file` directly
	wbc    string // command running `file` through `.wbc` bytes
}

fn skip_entry(rel string) string {
	if rel in c_skip {
		return rel
	}
	for prefix in c_skip_prefixes {
		if rel.starts_with(prefix) {
			return prefix
		}
	}
	return ''
}

fn dead_entries(seen_entries #[string]bool, a mem.Allocator) []string {
	dead := []string{@allocator: a}
	for entry in c_skip {
		if entry !in seen_entries {
			dead << '${entry} is in `c_skip` but not encountered, it should be removed from `c_skip`'@(a)
		}
	}
	for entry in c_skip_prefixes {
		if entry !in seen_entries {
			dead << '${entry} is in `c_skip_prefixes` but no file starts with it, it should be removed from `c_skip_prefixes`'@(a)
		}
	}
	for entry in c_exit_code_only {
		if entry !in seen_entries {
			dead << '${entry} is in `c_exit_code_only` but not encountered (or skipped), it should be removed from `c_exit_code_only`'@(a)
		}
	}
	for entry in c_compile_only {
		if entry !in seen_entries {
			dead << '${entry} is in `c_compile_only` but not encountered (or skipped), it should be removed from `c_compile_only`'@(a)
		}
	}
	return dead
}

fn build_wbc_run(root string, a mem.Allocator) string {
	w_exe :: exe.w(allocator: a) or { panic(err.msg()) }
	src :: os.join_path(root, 'tests', 'wbc', 'testdata', 'wbc_run.w', a)
	// NOTE: PID to keep parallel runs separate
	bin :: os.join_path(os.w_tmp_dir(a), 'wbc_run_${os.getpid()}'@(a), a)
	res :: os.execute('"${w_exe}" -b c -o "${bin}" "${src}"'@(a), a)
	assert res.exit_code == 0, 'building ${src} failed:\n${res.output}'
	return bin
}

fn file_runs(bin string, root string, rel string, a mem.Allocator) FileRuns {
	compile_only :: rel in c_compile_only
	run_mode :: if compile_only { 'compile' } else { 'direct' }
	wbc_mode :: if compile_only { 'load' } else { 'wbc' }
	file :: os.join_path(root, rel, a)
	file_defines :: defines.faster_exits(rel)
	return FileRuns{
		file:   rel
		direct: '"${bin}" ${run_mode} "${file}" ${file_defines}'@(a)
		wbc:    '"${bin}" ${wbc_mode} "${file}" ${file_defines}'@(a)
	}
}

// check returns the differences between the direct and `.wbc` results of `runs`.
fn check(runs []FileRuns, a mem.Allocator) []string {
	cmds := []string{@allocator: a}
	for t in runs {
		cmds << t.direct
		cmds << t.wbc
	}
	results :: jobs.execute(cmds, allocator: a)
	errs := []string{@allocator: a}
	for i, t in runs {
		direct := results[i * 2]
		wbc :: results[i * 2 + 1]
		if direct.exit_code != wbc.exit_code || (t.file !in c_exit_code_only && direct.output != wbc.output) {
			errs << '${t.file}:\n  direct (exit ${direct.exit_code}): `${t.direct}`\n${direct.output}\n  wbc (exit ${wbc.exit_code}): `${t.wbc}`\n${wbc.output}'@(a)
		}
	}
	return errs
}

fn test_wbc_all_w_files() {
	defines.set_headless_env()
	a := context.temp_allocator
	root := os.dir(@w.modules, a)
	bin := build_wbc_run(root, a)
	defer {
		os.rm(bin, a) or {}
	}

	runs := []FileRuns{@allocator: a}
	seen_entries := #[string]bool{@allocator: a}
	for dir in c_dirs {
		for file in os.walk_ext(os.join_path(root, dir, a), '.w', allocator: a) {
			rel := file.substr(int(root.len) + 1, int(file.len), a)
			entry := skip_entry(rel)
			if entry != '' {
				seen_entries[entry] = true
				continue
			}
			if os.file_name(rel, a).starts_with('error_') {
				continue
			}
			if rel in c_exit_code_only || rel in c_compile_only {
				seen_entries[rel] = true
			}
			runs << file_runs(bin, root, rel, a)
		}
	}
	assert runs.len > 0
	dead :: dead_entries(seen_entries, a)
	assert dead.len == 0, dead.join('\n', a)

	errs :: check(runs, a)
	for e in errs {
		eprintln('[ERROR] ${e}'@(a))
	}
	assert errs.len == 0, '${errs.len} of ${runs.len} file(s) differ between direct and `.wbc` runs'
}
