module asserts

import w
import w.vm
import w.code
import w.facts as _
import w.lexer
import w.parser
import w.bytecode as bc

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
