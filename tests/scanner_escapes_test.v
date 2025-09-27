import w.scanner
import w.token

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

		test_tokens := v
		mut filtered_tokens := []token.Token{}
		for token in tokens {
			$if debug_dump ? {
				dump(token.flat())
			}

			if token.kind !in ignore {
				filtered_tokens << token
			}
		}

		assert test_tokens.len > 0
		if test_tokens.len != filtered_tokens.len {
			for i, token in filtered_tokens {
				if test_tokens[i] != token.kind {
					eprintln('input `${test_tokens[i]}` does not match `${token.kind}` at index ${i}')
				}
			}
		}
		assert test_tokens.len == filtered_tokens.len
		for i, token in filtered_tokens {
			assert test_tokens[i] == token.kind, 'for `${code}`'
		}
	}
}

fn test_token_kind_without_whitespace() {
	code_and_expected := {
		'"\'"':       [token.Kind.string]
		'\'"\'':      [token.Kind.string]
		'\'"\'\'"\'': [token.Kind.string, .string]
		'"\'""\'"':   [token.Kind.string, .string]
		r'`\``':      [token.Kind.rune]
	}
	expect_token_kind(code_and_expected, [token.Kind.whitespace, .eof])!
}
