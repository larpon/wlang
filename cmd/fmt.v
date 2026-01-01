module main

import os
import flag
import w.lexer
import w.parser
import w.ast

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
				eprintln('run failed:\n${err.msg()}')
				exit(1)
			}
		} else {
			run(file_path_or_code, dump: opt.dump) or {
				eprintln('run failed:\n${err.msg()}')
				exit(1)
			}
		}
	} else {
		eprintln('TODO fix me error')
		exit(1)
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
	$if dump_source ? {
		eprintln('> run source code:')
		eprintln(source_code)
	}
	mut l := lexer.make(source: source_code, file: file_path)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut errors := ''
		for e in l.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}

	mut p := parser.make(
		tokens: tokens
		source: l.buffer
		file:   file_path
		mode:   .fmt
	)

	program := p.parse()!
	$if dump_ast ? {
		eprintln('> run parsed program AST:')
		program.dump()
	}
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
		}
		return error(errors.trim('\n'))
	}

	mut fmt := ast.Fmt{}
	code := fmt.format(program)
	println(code)
}
