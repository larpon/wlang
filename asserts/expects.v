module asserts

import w.token
import w.scanner
import w.parser

fn expect_token_kind(tests map[string][]token.Kind, ignore []token.Kind) ! {
	for code, v in tests {
		source_code := code
		file_path := '<`${code}`>'

		mut s := scanner.make(source: source_code, file: file_path)
		tokens := s.scan_all()
		if s.errors.len > 0 {
			mut errors := ''
			for e in s.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}

		test_token_kinds := v
		mut filtered_tokens := []token.Token{}
		for token in tokens {
			$if debug_dump_tests ? {
				dump(token.flat())
			}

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
details: `tests` kinds: ${test_token_kinds}. Expected token kinds: ${filtered_tokens.map(it.kind)}.\ncode: ${code}')
				}
				if test_kind != token.kind {
					eprintln('input `${test_kind}` does not match `${token.kind}` at index ${i}')
				}
			}
		}
		assert is_same_size, 'tests and filtered tokens are not the same size'
		for i, token in filtered_tokens {
			assert test_token_kinds[i] == token.kind, 'for `${code}`'
		}
	}
}

fn expect_scope_string(tests map[string]string) ! {
	for code, v in tests {
		source_code := code
		file_path := '<`${code}`>'

		mut s := scanner.make(source: source_code, file: file_path)
		tokens := s.scan_all()
		if s.errors.len > 0 {
			mut errors := ''
			for e in s.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}

		$if debug_dump_tests ? {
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
		$if debug_dump_tests ? {
			dump(stmt)
		}
		assert stmt.scope_string() == v, 'for `${code}`'
	}
}
