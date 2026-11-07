$import mem
$import os
$import strings
$import w
$import w.build
$import w.util.jobs

c_error_tests_path :: '${@code.dir}/wlang/errors'

c_pass_at :: 95.0

c_root_placeholder :: '@ROOT@'

c_vm_only_files :: [1]string{
	'error_module_on_vm_backend.w', // `$if @backend.vm { $error(...) }`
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

struct ErrorRun {
	name     string
	backend  string
	expected string
	cmd      string
}

fn test_cmd_error_output() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_cmd_error_output_tests', allocator: a) or { panic(err.msg()) }

	root := os.real_path(os.dir(@w.modules, a), a)

	// `test_modules/` holds the modules the tests import.
	w_files := []string{@allocator: a}
	for _, f in os.walk_ext(c_error_tests_path, '.w', allocator: a) {
		if !f.contains('/test_modules/') {
			w_files << f
		}
	}
	assert w_files.len > 0, 'no .w test files found in ${c_error_tests_path}'

	runs := []ErrorRun{@allocator: a}
	cmds := []string{@allocator: a}
	seen_vm_only_files := #[string]bool{@allocator: a}
	for _, w_file in w_files {
		name := os.file_name(w_file, a)
		if name in c_vm_only_files {
			seen_vm_only_files[name] = true
		}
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
			cmd := 'cd "${root}" && "${w_bin}" -b ${backend} run "${w_file}"'@(a)
			runs << ErrorRun{
				name:     name
				backend:  backend
				expected: expected
				cmd:      cmd
			}
			cmds << cmd
		}
	}
	for _, name in c_vm_only_files {
		assert name in seen_vm_only_files, '${name} is in `c_vm_only_files` but not encountered in ${c_error_tests_path} it should be removed from `c_vm_only_files`'
	}
	results := jobs.execute(cmds, allocator: a)

	errs := []string{@allocator: a}
	for i, run in runs {
		res := results[i]
		if res.exit_code == 0 {
			panic('${run.name}: expected non-zero exit code on the ${run.backend} backend but got 0\n${res.output}')
		}
		output := res.output.replace(root, c_root_placeholder, a)
		match_percent := strings.levenshtein_distance_percentage(output, run.expected)
		if match_percent >= c_pass_at {
			eprintln('[OK] ${run.name} (${run.backend}) passed at ${match_percent}'@(a))
		} else {
			errs << 'command: `${run.cmd}`:\n${run.name}: did not match (${match_percent} < ${c_pass_at}):\n  expected: ${run.expected.trim_space(a)}\n  actual:   ${output.trim_space(a)}'@(a)
		}
	}

	if errs.len > 0 {
		for _, e in errs {
			eprintln('[ERROR] ${e}'@(a))
		}
		assert false, '${errs.len} test(s) failed'
	}
}
