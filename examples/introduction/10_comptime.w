// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `$run` executes code while compiling and embeds the result as a literal / stativ value,
// `$if` and `$for`can be used to check certain compile time constructs like `@...` constants.

fn fib(n int) int {
	return if n < 2 { n } else { fib(n - 1) + fib(n - 2) }
}

// computed at compile time, the runtime program only contains the number
fib_25 :: $run fib(25)

fn main() {
	println('fib(25) = ${fib_25}')

	$if @os.wasm32_emcc {
		println('compiled in the browser (WebAssembly)')
	} $else {
		println('compiled natively')
	}
	$if @backend.vm {
		println('running on the W bytecode VM')
	}
	println('this line is ${@code.line} of ${@code.file}')
}
