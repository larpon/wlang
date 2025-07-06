module main

import readline
import os
import w.scanner
import w.parser
import w.interpreter

fn main() {
	args := os.args[1..]
	if args.len > 1 {
		println('Usage: w [source_code_or_file.w]')
		exit(64)
	} else if args.len == 1 {
		file_path_or_code := args[0]
		if os.is_file(file_path_or_code) {
			run_file(file_path_or_code) or { eprintln('run_file failed:\n${err.msg()}') }
		} else {
			run_code(file_path_or_code) or { eprintln('run_code failed:\n${err.msg()}') }
		}
	} else {
		run_repl()!
	}
}

fn run_file(path string) ! {
	run(path, true)!
}

fn run_code(code string) ! {
	run(code, false)!
}

fn run_repl() ! {
	mut rl := readline.Readline{}
	for {
		line := rl.read_line('>>> ') or { break }
		run(line, false)!
	}
}

fn run(source string, is_file bool) ! {
	mut source_code := ''
	mut file_path := ''
	if is_file {
		source_code = os.read_file(source)!
		file_path = source
	} else {
		source_code = source
		file_path = 'memory.w'
	}
	mut s := scanner.make(source: source_code, file: file_path)
	tokens := s.scan_all()
	if s.errors.len > 0 {
		mut errors := ''
		for e in s.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
	for token in tokens {
		println(token.flat())
	}

	mut p := parser.make(
		tokens: tokens
		source: s.buffer
		file:   file_path
	)
	p.init()
	stmt := p.parse()!
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
	dump(stmt)
	mut ip := interpreter.make(file: file_path)
	ip.execute(stmt)
	// dump(value)
	if ip.errors.len > 0 {
		mut errors := ''
		for e in ip.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
}
