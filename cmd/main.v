module main

import readline
import os
import w.scanner
import w.parser
import w.interpreter

@[params]
struct RunConfig {
	is_file bool
	verbose bool = true
}

fn main() {
	args := os.args[1..]
	if args.len > 1 {
		println('Usage: w [source_code_or_file.w]')
		exit(64)
	} else if args.len == 1 {
		file_path_or_code := args[0]
		if os.is_file(file_path_or_code) {
			run(file_path_or_code, is_file: true) or {
				eprintln('run_file failed:\n${err.msg()}')
				exit(1)
			}
		} else {
			run(file_path_or_code) or {
				eprintln('run_code failed:\n${err.msg()}')
				exit(1)
			}
		}
	} else {
		run_repl()!
	}
}

fn run_repl() ! {
	mut rl := readline.Readline{}
	mut source := []string{}
	for {
		line := rl.read_line('>>> ') or { break }
		lines := source.join('\n') + '\n' + line
		run(lines, verbose: false) or {
			eprintln('run failed:\n${err.msg()}')
			continue
		}
		source << line.trim_space()
	}
}

fn run(source string, config RunConfig) ! {
	mut source_code := ''
	mut file_path := ''
	if config.is_file {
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

	if config.verbose {
		for token in tokens {
			println(token.flat())
		}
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
	if config.verbose {
		dump(stmt)
	}
	mut ip := interpreter.make(
		source: s.buffer
		file:   file_path
	)
	val := ip.execute(stmt)
	if config.verbose {
		dump(val)
	}
	if ip.errors.len > 0 {
		mut errors := ''
		for e in ip.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}
}
