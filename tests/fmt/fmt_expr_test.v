import w.scanner
import w.parser
import w.ast

fn expect_formatted_string(tests map[string]string) ! {
	mut fmt := ast.Fmt{}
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
		assert ast.Fmt.format(stmt) == v, 'for `${code}`'
	}
}

fn test_results() {
	code_and_result := {
		'[1,2,3]':                          '[1, 2, 3]'
		'[1,2,3,]':                         '[1, 2, 3]'
		'[1.0,2.0,3.0]':                    '[1.0, 2.0, 3.0]'
		'[1.0,2.0,3.0,]':                   '[1.0, 2.0, 3.0]'
		'[1.2,2.1,3.3,]':                   '[1.2, 2.1, 3.3]'
		'["42","ddd",\'yo\']':              "['42', 'ddd', 'yo']"
		// TODO: make scanner handle escapes and/or fix this test...: '["42","ddd",\'yo\'\']':            '[\'42\', \'ddd\', "yo\'"]'
		'[true,false, true,   \t   false]': '[true, false, true, false]'
		'[1 + 2, 2 + 3, 3 + 3,]':           '[1 + 2, 2 + 3, 3 + 3]'
	}
	expect_formatted_string(code_and_result)!
}
