// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import w
import w.vm
import w.code
import w.errors

fn run_w_source(source string) !string {
	input := w.Input{
		source: source
		type:   .code
	}
	r, v, facts := code.interpret(
		vm_config: vm.Config{
			std: w.Std.out
		}
		input:     input
	) or { return error('code interpret failed: ${err.msg()}') }
	if v.errors.len > 0 {
		mut w_errors := ''
		for err in v.errors {
			w_errors += errors.pretty(facts, err) + '\n'
		}
		return error(w_errors.trim('\n'))
	}
	assert r == .ok
	return ''
}

// test_cstring_puts_writes_to_stdout verifies that a c'...' literal produces
// a valid null-terminated char* that libc's puts() can write to stdout.
fn test_cstring_puts_writes_to_stdout() {
	$if linux {
		run_w_source("\$import os; os.puts(c'Hello from W!')") or { panic(err.msg()) }
	}
}

// test_cstring_in_fn_main verifies c'...' works inside fn main().
fn test_cstring_in_fn_main() {
	$if linux {
		run_w_source("
\$import os
fn main() {
	os.puts(c'Hello from W!')
}") or {
			panic(err.msg())
		}
	}
}
