// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module asserts

import w
import w.facts as _ { Facts }
import w.token
import w.lexer
import w.errors

// expect_token_lexeme asserts that each code snippet produces exactly the expected raw lexeme
// for the first non-ignored token. Useful for verifying that the lexer preserves source text
// (e.g. escape sequences) without modification.
pub fn expect_token_lexeme(tests map[string]string, ignore []token.Kind) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for code_snippet, expected_lexeme in tests {
		input := w.Input{
			source: code_snippet
			type:   .code
		}

		wtrace := w.make_trace(.compile_time, 1)
		mut facts := Facts.new()
		input_id := facts.register_input(input)
		input_u8 := input.to(.buffer_u8)!

		mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
		tokens := l.lex_all()
		defer { unsafe { tokens.free() } }
		if l.errors.len > 0 {
			mut w_errors := ''
			for error in l.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}

		mut found := false
		for tok in tokens {
			if tok.kind in ignore {
				continue
			}
			assert tok.lexeme == expected_lexeme, 'for `${code_snippet}`: expected lexeme `${expected_lexeme}`, got `${tok.lexeme}`'
			found = true
			break
		}
		assert found, 'no non-ignored token found for `${code_snippet}`'
	}
}

pub fn expect_token_kind(tests map[string][]token.Kind, ignore []token.Kind) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for code_snippet, v in tests {
		input := w.Input{
			source: code_snippet
			type:   .code
		}

		wtrace := w.make_trace(.compile_time, 1)
		mut facts := Facts.new()
		defer { unsafe { facts.free() } }
		input_id := facts.register_input(input)
		input_u8 := input.to(.buffer_u8)!

		$if dump_source ? {
			eprintln('> (${@FN}) source code:')
			input.dump()
		}

		mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, wtrace: wtrace)
		tokens := l.lex_all()
		defer { unsafe { tokens.free() } }
		if l.errors.len > 0 {
			mut w_errors := ''
			for error in l.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}

		test_token_kinds := v
		mut filtered_tokens := []token.Token{}
		for token in tokens {
			if token.kind !in ignore {
				filtered_tokens << token
			}
		}

		assert test_token_kinds.len > 0
		is_same_size := test_token_kinds.len == filtered_tokens.len
		if !is_same_size {
			for i, token in filtered_tokens {
				test_kind := test_token_kinds[i] or {
					return error('equivalent input token could not be found for `${token.kind}` (${token.lexeme}) at index ${i}.
details: `tests` kinds: ${test_token_kinds}. Expected token kinds: ${filtered_tokens.map(it.kind)}.\ncode: ${code_snippet}')
				}
				if test_kind != token.kind {
					eprintln('input `${test_kind}` does not match `${token.kind}` at index ${i}')
				}
			}
		}
		assert is_same_size, 'tests and filtered tokens are not the same size'
		for i, token in filtered_tokens {
			assert test_token_kinds[i] == token.kind, 'for `${code_snippet}`'
		}
	}
}
