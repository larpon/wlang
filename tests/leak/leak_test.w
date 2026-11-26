$test {
	os: linux
	backends: c
}

$import mem
$import os
$import w.cc
$import w.exe
$import w.util.jobs

c_programs_to_test_for_leaks :: [17]string{
	'leak_str_join_default',
	'leak_str_join_arena',
	'leak_array_str_arena',
	'leak_arguments_arena',
	'leak_composite_str_default',
	'leak_map_str_arena',
	'leak_map_str_default',
	'leak_typeinfo_values',
	'leak_str_inter_parts',
	'leak_str_inter_at_alloc',
	'leak_str_inter_at_temp',
	'leak_str_inter_at_error',
	'leak_str_inter_print',
	'leak_toml_doc',
	'leak_toml_any',
	'leak_json_any',
	'leak_for_in_literal_and_allocator_fallback',
}

c_default_allocator_label :: 'w-default'

// asan_errors returns the errors of the ASan (`-b c`) run `asan` of the example `name`.
fn asan_errors(name string, asan os.Result, a mem.Allocator) []string {
	errs := []string{@allocator: a}
	if asan.exit_code != 0 || asan.output.contains('LeakSanitizer') {
		errs << '${name}: ASan (-b c) reported a leak or failure (exit ${asan.exit_code}):\n${asan.output}'@(a)
	} else if !asan.output.contains('ok') {
		errs << '${name}: ASan (-b c) did not run to completion (no "ok"):\n${asan.output}'@(a)
	} else {
		eprintln('[OK] ${name}: `-b c` + ASan/LSan leak-free (0 bytes)'@(a))
	}
	return errs
}

fn vm_errors(name string, vm os.Result, traced os.Result, a mem.Allocator) []string {
	errs := []string{@allocator: a}
	if vm.exit_code != 0 || !vm.output.contains('ok') {
		errs << '${name}: VM run failed (exit ${vm.exit_code}):\n${vm.output}'@(a)
	} else {
		eprintln('[OK] ${name}: VM run clean'@(a))
	}

	if traced.exit_code != 0 {
		errs << '${name}: `-d trace_allocators` VM run failed (exit ${traced.exit_code}):\n${traced.output}'@(a)
		return errs
	}
	allocs := 0
	frees := 0
	for line in traced.output.split_into_lines(a) {
		if !line.starts_with('${c_default_allocator_label} '@(a)) {
			continue
		}
		if line.contains(' alloc ') {
			allocs++
		} else if line.contains(' free ') {
			frees++
		}
	}
	if allocs != frees {
		errs << '${name}: VM leaked: ${allocs} default allocator allocation(s), ${frees} free(s)'@(a)
	} else {
		eprintln('[OK] ${name}: VM ${allocs} default allocation(s), all freed'@(a))
	}
	return errs
}

// test_no_leak tests programs in c_programs_to_test_for_leaks does not leak:
//   1. the `-b c` binary under AddressSanitizer/LeakSanitizer reports zero leaked bytes,
//   2. the same program runs to completion on the VM, and
//   3. every default allocator allocation done via the VM is freed again
// NOTE: this is not about testing if the VM lifecycle (init/run/shutdown) *itself* leaks
fn test_no_leak() {
	a := context.temp_allocator
	asan_cc :: cc.cc_command('', .asan, a) or {
		assert false, err.msg()
		return
	}.join(' ', a)
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }

	cmds := []string{@allocator: a}
	for name in c_programs_to_test_for_leaks {
		w_file :: os.join_path(@code.dir, '${name}.w'@(a), a)
		cmds << '"${w_bin}" -cc \'${asan_cc} -fsanitize=address,leak -g\' -b c run "${w_file}"'@(a)
		cmds << '"${w_bin}" -b vm run "${w_file}"'@(a)
		cmds << '"${w_bin}" -d trace_allocators -b vm run "${w_file}"'@(a)
	}
	results :: jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, name in c_programs_to_test_for_leaks {
		for e in asan_errors(name, results[i * 3], a) {
			errs << e
		}
		for e in vm_errors(name, results[i * 3 + 1], results[i * 3 + 2], a) {
			errs << e
		}
	}

	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} leak test(s) failed'
	}
}
