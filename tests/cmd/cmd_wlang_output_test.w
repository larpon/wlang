$test {
	compare: false // `[OK]` lines comes out unordered due to threading, output from *pair* .w/.txt files *is checked*
}

$import mem
$import os
$import runtime
$import w
$import w.build

c_tests_path :: '${@code.dir}/wlang'
c_tests_cmd_path :: @code.dir

c_vm_only_files :: [1]string{
	'println_fn_typed_var_call.w', // TODO: closures are not yet supported by C backend
}

fn test_no_stray_w_files_in_cmd_root() {
	// Currently no test runners pick-up files in `tests/cmd/`, so we error to have higher "hit rate"...
	a := context.temp_allocator
	cmd_dir := c_tests_cmd_path
	entries := os.ls(cmd_dir, a) or { panic(err.msg()) }
	stray := []string{@allocator: a}
	for _, entry in entries {
		// `_test.w` files are assumed test runners not stray programs
		if entry.ends_with('.w') && !entry.ends_with('_test.w') && os.is_file(os.join_path(cmd_dir, entry, a), a) {
			stray << entry
		}
	}
	assert stray.len == 0, 'stray .w file(s) directly in "tests/cmd/". Move them into tests/cmd/wlang/: ${stray}'
}

// resolve_match_file returns the `.<backend>.txt` of `w_file` if it exists, `.txt` otherwise.
fn resolve_match_file(w_file string, backend string, a mem.Allocator) string {
	base := w_file.all_before_last('.w', a)
	backend_file := '${base}.${backend}.txt'@(a)
	if os.is_file(backend_file, a) {
		return backend_file
	}
	return '${base}.txt'@(a)
}

fn run_output_files(w_files []string, w_bin string) []string {
	a := context.temp_allocator
	errs := []string{@allocator: a}
	for _, w_file in w_files {
		name := os.file_name(w_file, a)
		for _, backend in w.c_supported_backends {
			if backend == 'c' && name in c_vm_only_files {
				continue
			}
			expected_file := resolve_match_file(w_file, backend, a)
			if !os.is_file(expected_file, a) {
				panic('${name}: missing .txt file')
			}
			expected := os.read_file(expected_file, a) or {
				panic('${name}: failed to read .txt file: ${err.msg()}')
			}

			cmd := '"${w_bin}" -b ${backend} run "${w_file}"'@(a)
			res := os.execute(cmd, a)
			if res.exit_code != 0 {
				panic('${name}: exit code ${res.exit_code} on the ${backend} backend\n${res.output}')
			}

			actual := res.output
			if actual != expected {
				errs << 'command: `${cmd}`:\n${name}:\n  expected: ${expected.trim_space(a)}\n  actual:   ${actual.trim_space(a)}'@(a)
				continue
			}
			eprintln('[OK] ${name} (${backend})'@(a))
		}
	}
	return errs
}

fn test_cmd_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_cmd_output_tests', allocator: a) or { panic(err.msg()) }

	errors_path := os.join_path(c_tests_path, 'errors', a)
	errors_backtrace_path := os.join_path(c_tests_path, 'errors_backtrace', a)
	// `defines/` tests need specific `-d` flags to run, see `cmd_wlang_defines_test.v`.
	defines_path := os.join_path(c_tests_path, 'defines', a)
	w_files := []string{@allocator: a}
	for _, f in os.walk_ext(c_tests_path, '.w', allocator: a) {
		if !f.starts_with(errors_path) && !f.starts_with(errors_backtrace_path) && !f.starts_with(defines_path) {
			w_files << f
		}
	}
	assert w_files.len > 0, 'no .w test files found in ${c_tests_path}'

	workers := if w_files.len < runtime.nr_cpus() { w_files.len } else { runtime.nr_cpus() }
	chunk := (w_files.len + workers - 1) / workers
	threads := []thread []string{@allocator: a}
	for i := 0; i < w_files.len; i += chunk {
		end := if i + chunk > w_files.len { w_files.len } else { i + chunk }
		threads << spawn run_output_files(w_files.slice_view(i, end), w_bin)
	}
	errs := []string{@allocator: a}
	for _, result in threads.wait() {
		for _, e in result {
			errs << e
		}
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} test(s) failed'
	}
}
