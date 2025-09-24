import w.scanner
import w.parser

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

		$if debug_dump ? {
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
		$if debug_dump ? {
			dump(stmt)
		}
		assert stmt.scope_string() == v, 'for `${code}`'
	}
}

fn test_scope_results() {
	code_and_result := {
		'1 - 2':                      '(1 - 2)'
		'1 * 2':                      '(1 * 2)'
		'4 / 2':                      '(4 / 2)'
		'50 / 2 * 2 + 10 - 5':        '((((50 / 2) * 2) + 10) - 5)'
		'-a * b':                     '((-a) * b)'
		'!-a':                        '(!(-a))'
		'a + b + c':                  '((a + b) + c)'
		'a + b - c':                  '((a + b) - c)'
		'a * b * c':                  '((a * b) * c)'
		'a * b / c':                  '((a * b) / c)'
		'a + b / c':                  '(a + (b / c))'
		'a + b * c + d / e - f':      '(((a + (b * c)) + (d / e)) - f)'
		'3 + 4; -5 * 5':              '(3 + 4)((-5) * 5)'
		'5 > 4 == 3 < 4':             '((5 > 4) == (3 < 4))'
		'5 < 4 != 3 > 4':             '((5 < 4) != (3 > 4))'
		'3 + 4 * 5 == 3 * 1 + 4 * 5': '((3 + (4 * 5)) == ((3 * 1) + (4 * 5)))'
	}
	expect_scope_string(code_and_result)!
}
