module asserts

import w.token
import w.scanner
import w.parser
import w.vm

pub fn expect_token_kind(tests map[string][]token.Kind, ignore []token.Kind) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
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

pub fn expect_scope_string(tests map[string]string) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	assert tests.len > 0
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
		assert stmt.scope_string() == v, 'for `${code}`'
	}
}

fn compile_code_to_vm_function(code string, fn_name string) !vm.Fn {
	mut v := vm.make()
	c := vm.Config{
		source: code
	}
	mut f := v.compile(c) or {
		return error('(${@FILE_LINE}) ${@FN} VM compile failed: ${err.msg()}')
	}
	f.name = fn_name
	if v.errors.len > 0 {
		mut err_txt := ''
		for error in v.errors {
			err_txt += error.location.path + ': ' + error.text + '\n'
			// eprintln(error)
		}
		return error('(${@FILE_LINE}) ${@FN} VM compilation had errors:\n${err_txt}')
	}
	return f
}

@[params]
pub struct CompileCodeOptions {
pub:
	fn_name ?string
}

fn compile_code(code string, opts CompileCodeOptions) !(vm.VM, vm.Fn, vm.Config) {
	mut v := vm.make()
	c := vm.Config{
		source:                     code
		leave_stack_on_last_return: true
	}
	mut f := v.compile(c) or {
		return error('(${@FILE_LINE}) ${@FN} VM compile failed: ${err.msg()}')
	}
	if fn_name := opts.fn_name {
		f.name = fn_name
	}
	if v.errors.len > 0 {
		mut err_txt := ''
		for error in v.errors {
			err_txt += error.location.path + ': ' + error.text + '\n'
			// eprintln(error)
		}
		return error(err_txt)
	}
	return v, f, c
}

fn call_and_run(mut v vm.VM, f vm.Fn, c vm.Config) !vm.Result {
	v.stack_push(f)
	v.call(f, f.arity)!
	res := v.run(f, c)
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

pub fn expect_popped_value(tests map[string]vm.Value) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	for k, v in tests {
		mut av, af, ac := compile_code(k)!
		// dump(k)
		// av.disassemble('${k}', af.chunk)
		// dump(af.chunk.code)
		call_and_run(mut av, af, ac) or {
			av.stack_dump()
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
			return err
		}
		// dump(av.stack_ip)
		if av.stack_ip - 1 < 0 {
			av.stack_dump()
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
			return error('invalid stack access at ${av.stack_ip - 1}...')
		}

		if av.stack[av.stack_ip - 1] != v {
			av.stack_dump()
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
		}
		assert av.stack_pop() == v, ' for "${k}"'
	}
}

pub fn expect_last_popped_value(tests map[string]vm.Value) ! {
	$if asserts_test_expect_fn_called ? {
		assert false, '${@FN} was called'
	}
	for k, v in tests {
		mut av, af, ac := compile_code(k)!
		call_and_run(mut av, af, ac) or {
			av.stack_dump()
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
			return err
		}
		// dump(av.stack_ip)
		if av.stack[av.stack_ip] != v {
			av.stack_dump()
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
		}
		if av.stack_last_popped() != v {
			dump(av.stack_last_popped())
		}
		assert av.stack_last_popped() == v, ' for "${k}"'
	}
}
