// w:fmt off
// TODO: vtest build: false // TODO: some w stuff
module main

import os

multiline_string :: '1
2
3
4'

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
	// args := os.args[1..] TODO: undecided if W will ever get slicing syntax
	if args.len > 1 {
		println('Usage: w [source.v]')
		exit(64)
	} else if args.len == 1 {
		run_file(args[0])!
	} else {
		run_repl()!
	}
	/*
  * Hey
	*/
	_ := `A`

	a := 0x7B
	b := 0b01111011
	c := 0o173
	num := 1_000_000 // same as 1000000
	three := 0b0_11 // same as 0b11
	float_num := 3_122.55 // same as 3122.55
	hexa := 0xFF // same as 255
	oct := 0o17_3 // same as 0o173
	aa := i64(123)
	bb := u8(42)
	cc := i16(12345)
	f := 1.0
	f0 := 42e1 // 420
	f1 := f64(3.14)
	f2 := f32(3.14)
	f3 := 123e-2 // 1.23
	f4 := 456e+2 // 45600

  strt0 :: 'W00t wOOt'
  strs1 :: '\''
  strs2 :: '\'\''
  strd1 :: "\""
  strd2 :: "\"\""
  rune1 := `\``
  rune2 :: `A`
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
	mut lexer := Lexer.make(source)
	tokens := lexer.lex()
	for token in tokens {
		println(token)
	}
}
