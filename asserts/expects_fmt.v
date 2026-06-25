// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module asserts

import w
import w.ast
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.errors

pub fn format_w(code string) !string {
	input := w.Input{
		source: code
		type:   .code
	}

	mut facts := Facts.new()
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut p := parser.make(
		tokens: tokens
		buffer: l.buffer
		facts:  facts
		mode:   .fmt
	)

	program_ast := p.parse()!
	defer { unsafe { program_ast.free() } }
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	return ast.Fmt.format(program_ast, l.buffer)
}

@[params]
pub struct ExpectFormattedConfig {
pub:
	idempotent_checks u8 = 2 // extra format passes (to check for idempotent behavior)
}

pub fn expect_formatted(tests map[string]string, config ExpectFormattedConfig) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for code, expected in tests {
		actual := format_w(code)!
		assert actual == expected, 'for `${code}`:\n  expected: `${expected}`\n  actual:   `${actual}`'

		mut prev := actual
		for i in 0 .. config.idempotent_checks {
			reformatted := format_w(prev)!
			assert reformatted == prev, 'for `${code}`: not idempotent at pass ${i + 2}:\n  before: `${prev}`\n  after:  `${reformatted}`'
			prev = reformatted
		}
	}
}
