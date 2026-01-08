module code

import os
import w
import w.vm
import w.cat
import w.facts as _ { Facts }
import w.lexer
import w.parser
import w.bytecode { Closure, Fn }

$if time_code ? || time_all ? {
	import time
}
@[params]
pub struct Config {
pub:
	vm_config           vm.Config
	vm_compiler_config  vm.CompilerConfig
	cat_finalize_config cat.FinalizeConfig
}

pub fn interpret(config Config) !(vm.VM, vm.Result) {
	$if time_code ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> code ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	mut v := vm.make(config.vm_config)
	v.init()
	closure := compile(config)!
	v.stack_push(closure)
	v.call(closure, 0)!
	return v, v.run(closure, config.vm_compiler_config)
}

pub fn compile(config Config) !Closure {
	$if time_code ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> code ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	mut source_code := config.vm_compiler_config.source
	if os.is_file(config.vm_compiler_config.file) {
		source_code = os.read_file(config.vm_compiler_config.file)!
	}
	$if dump_source ? {
		eprintln('> code compile source code:')
		eprintln(source_code)
	}

	mut l := lexer.make(source: source_code, file: config.vm_compiler_config.file)
	tokens := l.lex_all()
	if l.errors.len > 0 {
		mut errors := ''
		for e in l.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}

	mut facts := Facts.new()
	mut p := parser.make(
		tokens: tokens
		source: l.buffer
		file:   config.vm_compiler_config.file
		facts:  facts
	)

	mut code_ast := p.parse()!
	$if dump_ast ? {
		eprintln('> code compile parsed ${code_ast.type} AST:')
		code_ast.dump()
	}
	if p.errors.len > 0 {
		mut errors := ''
		for e in p.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}

	mut acat := cat.make(facts: facts)
	acat.finalize(mut code_ast, config.cat_finalize_config)

	$if dump_program ? {
		eprintln('> compile final ${code_ast.type} AST:')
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

	mut c := vm.make_compiler(vm.CompilerConfig{ ...config.vm_compiler_config, facts: facts })
	// mut c := new_compiler(config)
	c.init(.script) // TODO: can this be removed everywhere in favor of code_ast.type ??
	c.compile(code_ast)!
	num_locals := c.symbols().len
	chunk := c.chunk()

	if c.errors.len > 0 {
		mut errors := ''
		for e in c.errors {
			errors += e.msg() + '\n'
			// v.errors << e
		}
		return error(errors.trim('\n'))
	}
	c.shutdown()

	return Closure{
		fun: Fn{
			arity:      0
			chunk:      chunk
			name:       w.c_program_fn_ident
			num_locals: num_locals
		}
	}
}
