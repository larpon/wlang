module asserts

import strings
import w
import w.vm
import w.cat
import w.code
import w.facts as _ { ScopeKey }
import w.token
import w.lexer
import w.parser
import w.bytecode as bc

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

pub fn expect_scope_string(tests map[string]string) ! {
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

		mut p := parser.make(
			tokens: tokens
			source: l.buffer
			file:   file_path
		)

		code_ast := p.parse()!
		$if dump_ast ? {
			eprintln('> parsed code AST:')
			code_ast.dump()
		}
		if p.errors.len > 0 {
			mut errors := ''
			for e in p.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}
		assert code_ast.scope_string() == v, 'for `${code_snippet}`'
	}
}

fn compile_code_to_vm_closure(source_code string, name string) !bc.Closure {
	mut v := vm.make()
	c := vm.CompilerConfig{
		source: source_code
	}
	mut closure := code.compile(code.Config{ vm_compiler_config: c })!
	closure.fun.name = name
	if v.errors.len > 0 {
		mut err_txt := ''
		for error in v.errors {
			err_txt += error.location.path + ': ' + error.text + '\n'
			// eprintln(error)
		}
		return error('(${@FILE_LINE}) ${@FN} VM compilation had errors:\n${err_txt}')
	}
	return closure
}

@[params]
pub struct CompileCodeOptions {
pub:
	fn_name ?string
}

fn compile_code(source_code string, opts CompileCodeOptions) !(vm.VM, bc.Closure, vm.CompilerConfig) {
	mut v := vm.make(
		std:                        w.Std.err
		leave_stack_on_last_return: true
	)
	c := vm.CompilerConfig{
		source: source_code
	}
	mut closure := code.compile(code.Config{ vm_compiler_config: c })!
	if fn_name := opts.fn_name {
		closure.fun.name = fn_name
	}
	if v.errors.len > 0 {
		mut err_txt := ''
		for error in v.errors {
			err_txt += error.location.path + ': ' + error.text + '\n'
			// eprintln(error)
		}
		return error(err_txt)
	}
	return v, closure, c
}

fn call_and_run(mut v vm.VM, closure bc.Closure, c vm.CompilerConfig) !vm.Result {
	v.stack_push(closure)
	v.call(closure, closure.fun.arity)!
	res := v.run(closure, c)
	if res != .ok {
		if v.errors.len > 0 {
			mut errors := ''
			for e in v.errors {
				errors += e.msg() + '\n'
			}
			return error(errors.trim('\n'))
		}
	}
	return res
}

pub fn expect_popped_value(tests map[string]bc.Value) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for k, v in tests {
		mut av, acl, acf := compile_code(k)!

		// av.disassemble('${k}', acl.fun.chunk)

		call_and_run(mut av, acl, acf) or {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			return err
		}

		if av.stack_ip - 1 < 0 {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			return error('invalid stack access at ${av.stack_ip - 1}')
		}

		if av.stack[av.stack_ip - 1] != v {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
		}
		assert av.stack_pop() == v, ' for "${k}"'
	}
}

pub fn expect_last_popped_value(tests map[string]bc.Value) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	for k, v in tests {
		mut av, acl, acf := compile_code(k)!
		call_and_run(mut av, acl, acf) or {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			return err
		}

		last_pop := av.stack_last_popped()
		if last_pop != v {
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			dump(last_pop)
		}
		assert last_pop == v
	}
}

pub struct ErrorMatch {
pub:
	error   string
	pass_at f32
}

pub fn expect_errors(tests map[string]ErrorMatch) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
	mut i := 0
	mut last_tested := ''
	for k, v in tests {
		if v.pass_at < 1 {
			return error('\n[ERROR] very low pass threshold encountered. Did you mean "${100 * v.pass_at}" instead of "${v.pass_at}"?')
		}
		i++
		last_tested = k
		mut av, acl, acf := compile_code(k) or {
			match_percent := strings.levenshtein_distance_percentage(err.msg(), v.error)
			if match_percent >= v.pass_at {
				eprintln('[PASS] the error "${v.error}" passed at ${match_percent}')
				assert true
				if i == tests.len {
					return
				}
				continue
			}
			eprintln('\n[ERROR] (at compile time) the expected error:\n"${v.error}"\ndid not match close enough (got: ${match_percent}, want: ${v.pass_at}) to\n"${err.msg()}"')
			break
		}
		call_and_run(mut av, acl, acf) or {
			match_percent := strings.levenshtein_distance_percentage(err.msg(), v.error)
			if match_percent >= v.pass_at {
				eprintln('[PASS] the error "${v.error}" passed at ${match_percent}')
				assert true
				if i == tests.len {
					return
				}
				continue
			}
			eprintln('\n[ERROR] the expected error:\n"${v.error}"\ndid not match close enough (got: ${match_percent}, want: ${v.pass_at}) to\n"${err.msg()}"')
			av.stack_dump()
			av.disassemble('${k}', acl.fun.chunk)
			break
		}
		eprintln('\n[ERROR] expected: "${k}" to fail with "${v.error}", but it did not')
		av.stack_dump()
		av.disassemble('${k}', acl.fun.chunk)
		assert false
	}
	eprintln('\n[ERROR] not all failed as expected, iterated ${i} of ${tests.len} tests, last tested was: "${last_tested}"')
	assert false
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
