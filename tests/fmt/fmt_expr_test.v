import w
import w.facts as _ { Facts }
import w.ast
import w.lexer
import w.parser
import w.errors

fn expect_formatted_string(tests map[string]string) ! {
	mut fmt := ast.Fmt{}
	for code, v in tests {
		input := w.Input{
			source: code
			type:   .code
		}

		mut facts := Facts.new()
		input_id := facts.register_input(input)
		input_u8 := input.to(.buffer_u8)!

		$if dump_source ? {
			eprintln('> expect_formatted_string source code:')
			input.dump()
		}

		mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
		tokens := l.lex_all()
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
		)

		program := p.parse()!
		$if dump_ast ? {
			eprintln('> expect_formatted_string parsed program AST:')
			program.dump()
		}
		if p.errors.len > 0 {
			mut w_errors := ''
			for error in p.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}
		assert ast.Fmt.format(program) == v, 'for `${code}`'
	}
}

// expect_formatted_fmt_mode parses each input in formatter mode (so comments are kept and
// anchored) and asserts the formatted output matches.
fn expect_formatted_fmt_mode(tests map[string]string) ! {
	for code, v in tests {
		input := w.Input{
			source: code
			type:   .code
		}

		mut facts := Facts.new()
		input_id := facts.register_input(input)
		input_u8 := input.to(.buffer_u8)!

		mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
		tokens := l.lex_all()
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

		program := p.parse()!
		if p.errors.len > 0 {
			mut w_errors := ''
			for error in p.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}
		assert ast.Fmt.format(program) == v, 'for `${code}`'
	}
}

fn test_comments() {
	code_and_result := {
		// trailing line comment on a declaration
		'x := 5 // hi\ny := 6':                 'x := 5 // hi\ny := 6'
		// standalone comment on its own line between statements
		'x := 1\n// standalone\ny := 2':        'x := 1\n// standalone\ny := 2'
		// leading doc comment
		'// doc\nx := 1':                       '// doc\nx := 1'
		// trailing line + dangling comment inside a block
		'fn f() {\na := 1 // inner\n// end\n}': 'f :: fn f() {\n  a := 1 // inner\n  // end\n}'
		// trailing line and block comments on struct fields
		'struct P {\nx int // ex\ny int\n}':    'struct P {\nx int // ex\ny int\n}'
		'struct P {\nx int /* b */\n}':         'struct P {\nx int /* b */\n}'
	}
	expect_formatted_fmt_mode(code_and_result)!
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

fn test_foreign_decl() {
	code_and_result := {
		'libm :: \$system_library "libm"\nfn pow(x f64, y f64) f64 \$foreign libm':           "libm :: \$system_library 'libm'\npow :: fn pow(x f64, y f64) f64 \$foreign libm"
		'libm :: \$system_library "libm"\nfn power(x f64, y f64) f64 \$foreign libm \'pow\'': "libm :: \$system_library 'libm'\npower :: fn power(x f64, y f64) f64 \$foreign libm 'pow'"
	}
	expect_formatted_string(code_and_result)!
}

fn test_attributes_struct_decl() {
	code_and_result := {
		'@[params]\nstruct A { x int }':            '@[params]\nstruct A {\nx int\n}'
		'@[a]\n@[b: 5]\nstruct B { y int }':        '@[a; b: 5]\nstruct B {\ny int\n}'
		"@[a; b: 'x'; c]\nstruct C { z int }":      "@[a; b: 'x'; c]\nstruct C {\nz int\n}"
		'@[unused]\nunion U2 { i int\n s string }': '@[unused]\nunion U2 {\ni int\ns string\n}'
	}
	expect_formatted_string(code_and_result)!
}
