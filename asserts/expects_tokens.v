module asserts

import w.token
import w.lexer

pub fn expect_token_kind(tests map[string][]token.Kind, ignore []token.Kind) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for code_snippet, v in tests {
		source_code := code_snippet
		file_path := '<`${code_snippet}`>'

		mut l := lexer.make(source: source_code, file: file_path)
		tokens := l.lex_all()
		if l.errors.len > 0 {
			mut errors := ''
			for e in l.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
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
