import w.valid
import w.vm
import os

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run(file string) ! {
	eprintln('[INFO] running ${file}')
	source_code := os.read_file(file)!
	file_path := file //'<memory>'
	mut v := vm.make()
	r := v.interpret(
		source: source_code
		file:   file_path
		// check_config: valid.CheckConfig{
		// 	add_main_if_missing: true
		// }
	) or { return error('VM interpreter failed: ${err.msg()}') }
	if v.errors.len > 0 {
		mut err_txt := ''
		for error in v.errors {
			err_txt += error.location.path + ': ' + error.text + '\n'
			// eprintln(error)
		}
		return error(err_txt)
	}
	assert r == .ok
}

fn test_vm() {
	tests_root_path := c_tests_root_path
	files := os.walk_ext(tests_root_path, '.w')
	mut errors := []string{}
	for file in files {
		if os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[ERROR] ${file}:\n${err.msg()}')
			errors << err.msg()
		}
		eprintln('[OK] ${file}')
	}
	assert files.len > 0
	if errors.len > 0 {
		for e in errors {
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
