module main

import readline
import os
import flag
import w.scanner
import w.parser

@[params]
struct RunConfig {
	is_file bool
	dump    bool
}

@[params]
struct Options {
	dump  bool
	help  bool     @[short: h]
	paths []string @[tail]
}

fn main() {
	opt, _ := flag.to_struct[Options](arguments(), skip: 1)!
	if opt.help {
		println(flag.to_doc[Options]()!)
		exit(0)
	}
	paths := opt.paths
	if paths.len > 1 {
		println('Usage: w [source_code_or_file.w]')
		exit(64)
	} else if paths.len == 1 {
		file_path_or_code := paths[0]
		if os.is_file(file_path_or_code) {
			run(file_path_or_code, is_file: true, dump: opt.dump) or {
				eprintln('run_file failed:\n${err.msg()}')
				exit(1)
			}
		} else {
			run(file_path_or_code, dump: opt.dump) or {
				eprintln('run_code failed:\n${err.msg()}')
				exit(1)
			}
		}
	} else {
		run_repl(opt)!
	}
}

fn run_repl(opt Options) ! {
	mut rl := readline.Readline{}
	mut source := []string{}
	for {
		line := rl.read_line('>>> ') or { break }
		lines := source.join('\n') + '\n' + line
		run(lines, dump: opt.dump) or {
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
		file_path = '<memory>'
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

	if config.dump {
		for token in tokens {
			dump(token.flat())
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
	if config.dump {
		dump(stmt)
	}
	panic('disabled old interpreter')
	// mut ip := interpreter.make(
	// 	source: s.buffer
	// 	file:   file_path
	// )
	//
	// val := ip.interpret(stmt)
	// if ip.errors.len > 0 {
	// 	mut errors := ''
	// 	for e in ip.errors {
	// 		errors += e.msg() + '\n'
	// 	}
	// 	return error(errors.trim('\n'))
	// }
	// if config.dump {
	// 	dump(val)
	// }
}
