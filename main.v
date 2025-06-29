module main

import readline
import os
import w.scanner
import w.parser

fn main() {
	args := os.args[1..]
	if args.len > 1 {
		println('Usage: w [source.v]')
		exit(64)
	} else if args.len == 1 {
		run_file(args[0])!
	} else {
		run_repl()!
	}
}

fn run_file(path string) ! {
	run(os.read_file(path)!)!
}

fn run_repl() ! {
	mut rl := readline.Readline{}
	for {
		line := rl.read_line('>>> ') or { break }
		run(line)!
	}
}

fn run(source string) ! {
	mut s := scanner.make(source)
	tokens := s.scan_all()!
	for token in tokens {
		println(token.flat())
	}

	mut p := parser.make(parser.Config{ tokens: tokens })
	p.init()
	stmt := p.parse_all()!

	dump(stmt)
}
