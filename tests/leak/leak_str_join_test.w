$test {
	os: linux
	backends: c
}

$import mem
$import os
$import w.exe
$import w.util.jobs

c_examples :: [13]string{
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
}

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

// test_str_join_no_leak tests interpolation and `join()` do not leak: the `-b c` binary under
// AddressSanitizer/LeakSanitizer reports zero leaked bytes.
fn test_str_join_no_leak() {
	a := context.temp_allocator
	if !test.asan_available() {
		assert false, 'gcc/AddressSanitizer not available'
		return
	}
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }

	cmds := []string{@allocator: a}
	for _, name in c_examples {
		w_file := os.join_path(@code.dir, '${name}.w'@(a), a)
		cmds << '"${w_bin}" -cc \'gcc -fsanitize=address,leak -g\' -b c run "${w_file}"'@(a)
	}
	results := jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, name in c_examples {
		for _, e in asan_errors(name, results[i], a) {
			errs << e
		}
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} leak test(s) failed'
	}
}
