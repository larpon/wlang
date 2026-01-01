import w.lexer
import w.parser
import w.ast

fn expect_formatted_string(tests map[string]string) ! {
	mut fmt := ast.Fmt{}
	for code, v in tests {
		source_code := code
		file_path := '<`${code}`>'

		$if dump_source ? {
			eprintln('> expect_formatted_string source code:')
			eprintln(source_code)
		}
		mut l := lexer.make(source: source_code, file: file_path)
		tokens := l.lex_all()
		if l.errors.len > 0 {
			mut errors := ''
			for e in l.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}

		mut p := parser.make(
			tokens: tokens
			source: l.buffer
			file:   file_path
		)

		program := p.parse()!
		$if dump_ast ? {
			eprintln('> expect_formatted_string parsed program AST:')
			program.dump()
		}
		if p.errors.len > 0 {
			mut errors := ''
			for e in p.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}
		assert ast.Fmt.format(program) == v, 'for `${code}`'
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
		// TODO: make lexer handle escapes and/or fix this test...: '["42","ddd",\'yo\'\']':            '[\'42\', \'ddd\', "yo\'"]'
		'[true,false, true,   \t   false]': '[true, false, true, false]'
		'[1 + 2, 2 + 3, 3 + 3,]':           '[1 + 2, 2 + 3, 3 + 3]'
	}
	expect_formatted_string(code_and_result)!
}
