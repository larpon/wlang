import w.scanner
import w.parser
import w.archive.interpreter_v1 as interpreter
import os

const c_tests_root_path = os.join_path(os.real_path(@DIR))

fn run(file string) ! {
	source_code := os.read_file(file)!
	mut s := scanner.make(source: source_code, file: file)
	// eprintln('scanning "${file}"...')
	tokens := s.scan_all()
	if s.errors.len > 0 {
		mut errors := ''
		for e in s.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
	mut p := parser.make(
		tokens: tokens
		source: s.buffer
		file:   file
	)
	p.init()
	// eprintln('parsing "${file}"...')
	stmt := p.parse()!
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
	mut ip := interpreter.make(file: file)
	// eprintln('interpreting "${file}"...')
	ip.execute(stmt)
	if ip.errors.len > 0 {
		mut errors := ''
		for e in ip.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
}

fn test_interpreter() {
	tests_root_path := c_tests_root_path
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
	assert files.len > 0
	assert true
}

fn test_interpreter_errors() {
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
