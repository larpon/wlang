module main

import os

struct Pos {
	index int
	col   int
	line  int
}

struct Msg {
	pos  Pos
	text string
}

fn main() {
	args := os.args[1..]
	if args.len > 1 {
		println('Usage: w [script]')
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
	println('>>> TODO')
	// mut rl := readline.Readline{}
	// for {
	// 	line := rl.read_line('>>> ') or { break }
	// 	run(line)!
	// }
}

fn run(source string) ! {
	mut scanner := Scanner.make(source)
	tokens := scanner.scan()
	for token in tokens {
		println(token)
	}
}
