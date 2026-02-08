import os
import w
import w.vm
import w.code
import w.errors

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run(file string) ! {
	eprintln('[INFO] running ${file}')

	input := w.Input{
		source: file
		type:   .file
	}

	r, v, facts := code.interpret(
		vm_config: vm.Config{
			std: w.Std.err
		}
		input:     input
	) or { return error('code interpret failed: ${err.msg()}') }
	if v.errors.len > 0 {
		mut w_errors := ''
		for error in v.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	assert r == .ok
}

fn test_vm() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	mut errs := []string{}
	for file in files {
		if os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[ERROR] ${file}:\n${err.msg()}')
			errs << err.msg()
		}
		eprintln('[OK] ${file}')
	}
	assert files.len > 0
	if errs.len > 0 {
		for e in errs {
			eprintln('[ERROR] ${e}')
		}
		panic('[ERROR] The above tests failed')
		// assert false
	}
	assert true
}

fn test_vm_errors() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	for file in files {
		if !os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[OK] Correctly errored "${err.msg()}"')
			continue
		}
		eprintln('[ERROR] ${file}')
		panic('[ERROR] The above test failed')
	}
	assert files.len > 0
}
