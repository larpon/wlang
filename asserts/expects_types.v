// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module asserts

import w
import w.cat
import w.facts as _ { Facts, ScopeKey }
import w.types
import w.lexer
import w.parser
import w.errors

pub struct TypeCheck {
	scope_id          string
	ident             string
	type_object       types.Object
	expected_scope_id string
	refs              bool
}

@[params]
pub struct VarTypeCheckConfig {
pub:
	hints w.Hints = ~w.Hints.zero()
}

pub fn make_var_type_check(scope_id string, ident string, expected_scope_id string, expected types.Type, config VarTypeCheckConfig) TypeCheck {
	// TODO: V BUG? why did we need this juggling?
	mut hints := config.hints
	if hints == ~w.Hints.zero() {
		hints = w.Hints.zero()
		hints.set(.const)
		hints.set(.compile_time_const)
	}
	return TypeCheck{
		scope_id:          scope_id
		ident:             ident
		type_object:       types.Var{
			ident: ident
			type:  expected
			hints: hints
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
		input := w.Input{
			source: code_snippet
			type:   .code
		}

		wtrace := w.make_trace(.compile_time, 1)
		mut facts := Facts.new()
		env := w.BuildEnv{}
		facts.env = &env
		input_id := facts.register_input(input)
		input_u8 := input.to(.buffer_u8)!

		// $if dump_source ? {
		// 	eprintln('> (${@FN}) source code:')
		// 	input.dump()
		// }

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

		mut p := parser.make(
			wtrace: wtrace
			tokens: tokens
			buffer: l.buffer
			facts:  facts
		)

		mut code_ast := p.parse()!
		$if dump_ast ? {
			eprintln('> parsed code (${@FN}) AST:')
			code_ast.dump()
		}
		if p.errors.len > 0 {
			mut w_errors := ''
			for error in p.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}

		mut acat := cat.make(facts: facts, wtrace: wtrace)
		defer {
			acat.free()
		}

		acat.include_builtin()!
		acat.finalize(mut code_ast)!

		$if dump_program ? {
			eprintln('> compile final ${code_ast.type} (${@FN}) AST:')
			code_ast.dump()
		}
		if code_ast.has_errors() {
			mut w_errors := ''
			for error in code_ast.errors {
				w_errors += errors.pretty(facts, error) + '\n'
			}
			return error(w_errors.trim('\n'))
		}

		for type_check in type_checks {
			sk := ScopeKey.from_id(type_check.scope_id)
			obj, obj_scope := facts.find_object_or_error(type_check.ident, sk) or {
				$if dump_source ? {
					eprintln('> code (${@MOD}.${@FN}):')
					input.dump()
				}
				return error('[ERROR] type object was not found: ${err.msg()}')
			}
			assert obj == type_check.type_object
			assert obj_scope.name == type_check.expected_scope_id
		}
		// dump(facts)
	}
}
