import w.vm
import os

const debug_dump = true

fn run(file string) ! {
	source_code := os.read_file(file)!
	file_path := 'memory.w'
	mut v := vm.make()
	r := v.interpret(source: source_code, file: file_path, dump: debug_dump) or {
		return error('VM interpreter failed: ${err.msg()}')
	}
	if v.errors.len > 0 {
		for error in v.errors {
			eprintln(error)
		}
	}
	if debug_dump {
		dump(r)
	}
	assert r == .ok
}

fn test_parser() {
	tests_root_path := os.join_path(os.real_path(@VMODROOT), 'tests', 'vm', 'parser')
	files := os.walk_ext(tests_root_path, '.w')
	for file in files {
		if os.file_name(file).starts_with('error_') {
			// eprintln('[SKIP] "${file}"...')
			continue
		}
		run(file) or {
			eprintln('[ERROR] ${file}:\n${err.msg()}')
			panic('[ERROR] The above test failed')
		}
		eprintln('[OK] ${file}')
	}
	assert true
}

// fn test_parser_errors() {
// 	tests_root_path := os.join_path(os.real_path(@VMODROOT), 'tests', 'parser')
// 	files := os.walk_ext(tests_root_path, '.w')
// 	for file in files {
// 		if !os.file_name(file).starts_with('error_') {
// 			// eprintln('[SKIP] "${file}"...')
// 			continue
// 		}
// 		run(file) or {
// 			eprintln('[OK] Correctly errored "${err.msg()}"')
// 			continue
// 		}
// 		eprintln('[ERROR] ${file}')
// 		panic('[ERROR] The above test failed')
// 	}
// }
