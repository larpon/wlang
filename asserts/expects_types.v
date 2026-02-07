module asserts

import w.cat
import w.facts as _ { ScopeKey }
import w.types
import w.lexer
import w.parser

pub struct TypeCheck {
	scope_id          string
	ident             string
	type_object       types.Object
	expected_scope_id string
	refs               bool
}

pub fn make_var_type_check(scope_id string, ident string, expected_scope_id string, expected types.Type) TypeCheck {
	return TypeCheck{
		scope_id:          scope_id
		ident:             ident
		type_object:       types.Var{
			ident: ident
			type:  expected
		}
		expected_scope_id: expected_scope_id
	}
}

pub fn make_type_check(scope_id string, ident string, expected_scope_id string, expected types.Type) TypeCheck {
	return TypeCheck{
		scope_id:          scope_id
		ident:             ident
		type_object:       expected
		expected_scope_id: expected_scope_id
	}
}

pub fn expect_types(tests map[string][]TypeCheck) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for code_snippet, type_checks in tests {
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

		mut p := parser.make(
			tokens: tokens
			source: l.buffer
			file:   file_path
		)

		mut code_ast := p.parse()!
		$if dump_ast ? {
			eprintln('> parsed code (${@FN}) AST:')
			code_ast.dump()
		}
		if p.errors.len > 0 {
			mut errors := ''
			for e in p.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}

		facts := p.facts
		mut acat := cat.make(facts: facts)
		acat.finalize(mut code_ast)

		$if dump_program ? {
			eprintln('> compile final ${code_ast.type} (${@FN}) AST:')
			code_ast.dump()
		}
		if code_ast.errors.len > 0 {
			mut errors := ''
			for e in code_ast.errors {
				errors += e.msg() + '\n'
				// v.errors << e
			}
			return error(errors.trim('\n'))
		}

		for type_check in type_checks {
			sk := ScopeKey.from_id(type_check.scope_id)
			obj, obj_scope := facts.find_object_or_error(type_check.ident, sk) or {
				$if dump_source ? {
					eprintln('> code (${@MOD}.${@FN}):')
					eprintln(source_code)
				}
				return error('[ERROR] type object was not found: ${err.msg()}')
			}
			assert obj == type_check.type_object
			assert obj_scope.name == type_check.expected_scope_id
		}
		// dump(facts)
	}
}
