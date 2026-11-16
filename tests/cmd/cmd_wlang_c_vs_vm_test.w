// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // TODO: too slow for the VM and for the `jit` backend, which runs the parallel jobs of `spawn` one at a time
}

$import os
$import w.exe
$import w.test.defines
$import w.util.jobs

c_walker_dirs :: [4]string{'tests', 'examples', 'modules/flag/tests', 'modules/gfx'}

// NOTE: only the non-`_test.w` files are traversed since `wlang test` compare C/VM output of `_test.w` files already
// NOTE: both stdout and stderr is compared

// TODO: bring this list down...
c_w_c_vs_vm_ignore_file :: [25]string{
	// closure(s) in C:
	'tests/cmd/wlang/println_fn_typed_var_call.w',
	// Works but prints OS thread ids which differ between each run/backend
	'examples/introduction/09_threads.w',
	// Has `$if @backend.vm` so output differs
	'examples/introduction/10_comptime.w',
	'examples/sdl/sdl_demoscene.w',
	// Works but output different memory addresses
	'tests/common/memory_malloc.w',
	'tests/common/memory_malloc_and_free.w',
	'tests/common/memory_malloc_sleep_free.w',
	// Need `-d iters=<n>` to run, see `tests/leak/`
	'tests/leak/leak_addr_of_locals.w',
	'tests/leak/leak_context_in_calls.w',
	// TODO: C comptime backend (stderr) fallback notice VM comptime backend
	'tests/common/comptime_run_cmp_nested_struct.w',
	'tests/common/comptime_run_reach.w',
	// Invalid W / VM fails
	'tests/cmd/wlang/errors/ffi_user_lib_not_found.w',
	// Parser/fmt that does not run / different errors
	'tests/fmt/comment/comment_hell.w',
	'tests/parser/closure_local_fn.w',
	'tests/parser/closure_local_fn_as_var.w',
	'tests/parser/closure_local_fn_return_type.w',
	'tests/parser/return_type_fn.w',
	'tests/parser/struct_instance_method_call_as_var.w',
	// Ignore for VM speed reasons / tested in other ways
	'tests/wbc/testdata/wbc_run.w',
	'tests/cat/testdata/comptime_backend_run.w',
	// Gfx differences (in terminal/output)
	'examples/gfx/term_cube.w',
	'examples/gfx/cube_text.w',
	// Need an X server and `-d gfx_window=x11`, see `modules/gfx/tests/window_x11_test.w`
	'modules/gfx/tests/testdata/window_place.w',
	'modules/gfx/tests/testdata/display_events.w',
	// A Windows program, see `modules/gfx/tests/window_win32_test.w`
	'modules/gfx/tests/testdata/window_win32.w',
}

fn testsuite_begin() {
	// TODO: figure out if better solutions for this exists.
	// Make the dogfight asset cache warm VM and C runs of `examples/dogfight` print the same...
	a := context.temp_allocator
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	dogfight := os.join_path(os.dir(@w.modules, a), 'examples', 'dogfight', 'dogfight.w', a)
	os.execute('"${w_bin}" -b c run "${dogfight}"'@(a), a)
}

fn c_skip(rel string) bool {
	base := os.file_name(rel, context.temp_allocator)
	// NOTE: `tests/c/` is C backend only (e.g. real OS threads).
	// W's VM support the syntax but executes synchronously. See `tests/c/c_test.w`
	return base.starts_with('error_') || rel.starts_with('tests/c/') || rel.contains('infinite') || base.ends_with('_test.w')
}

fn test_c_backend_matches_vm_on_suite() {
	a := context.temp_allocator
	w_bin := exe.w(allocator: a) or {
		assert false, 'failed to find the W executable: ${err.msg()}'
		return
	}
	if os.execute('tcc -v', a).exit_code != 0 && os.execute('cc --version', a).exit_code != 0 {
		assert false, 'no C compiler (tcc/cc) found'
		return
	}
	root := os.dir(@w.modules, a)
	// NOTE: PID to keep parallel runs separate, the outputs are kept if a program differs
	tmp := os.join_path(os.w_tmp_dir(a), 'w_cmd_wlang_c_vs_vm_test_${os.getpid()}'@(a), a)
	os.mkdir_all(tmp, allocator: a) or {}

	files := []string{@allocator: a}
	for dir in c_walker_dirs {
		for file in os.walk_ext(os.join_path(root, dir, a), '.w', allocator: a) {
			files << file
		}
	}
	files.sort()
	assert files.len > 0

	rels := []string{@allocator: a}
	known_seen := #[string]bool{@allocator: a}
	skipped := 0
	for file in files {
		rel := file.substr(int(root.len) + 1, int(file.len), a)
		if c_skip(rel) {
			skipped++
			continue
		}
		if rel in c_w_c_vs_vm_ignore_file {
			known_seen[rel] = true
			continue
		}
		rels << rel
	}

	cmds := []string{@allocator: a}
	for rel in rels {
		file := os.join_path(root, rel, a)
		flags := defines.faster_exits(rel, as_d_flags: true, allocator: a)
		cmds << '"${w_bin}" ${flags} -b vm run "${file}"'@(a)
		cmds << '"${w_bin}" ${flags} -b c run "${file}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)

	failures := []string{@allocator: a}
	for i, rel in rels {
		vm := results[i * 2]
		c := results[i * 2 + 1]

		safe := rel.replace('/', '_', a)
		os.write_file(os.join_path(tmp, '${safe}.vm.out'@(a), a), vm.output, a) or {}
		os.write_file(os.join_path(tmp, '${safe}.c.out'@(a), a), c.output, a) or {}

		if vm.output != c.output {
			failures << '${rel} stdout differs:\n--- VM ---\n${vm.output}\n--- C ---\n${c.output}'@(a)
		} else if vm.exit_code != c.exit_code {
			failures << '${rel} exit code differs: vm=${vm.exit_code} c=${c.exit_code}'@(a)
		}
	}

	eprintln('[${@code.fn}] compared=${rels.len} matched=${rels.len - failures.len} known_diff=${known_seen.len}/${c_w_c_vs_vm_ignore_file.len} skipped=${skipped}')

	if failures.len > 0 {
		eprintln('--- VM vs C mismatches (add to c_w_c_vs_vm_ignore_file if it is known bug) ---')
		for f in failures {
			eprintln(f)
		}
		eprintln('the VM and C outputs are in ${tmp}'@(a))
	} else {
		os.rmdir_all(tmp, a) or {}
	}
	assert failures.len == 0, '${failures.len} program(s) differ between VM and C (see above)'
	// Keep the exclusion list complete every listed file must still exist in collected list
	stale := []string{@allocator: a}
	for rel in c_w_c_vs_vm_ignore_file {
		if rel !in known_seen {
			stale << rel
		}
	}
	assert stale.len == 0, 'stale c_w_c_vs_vm_ignore_file entries (no longer walked): ${stale}'
}
