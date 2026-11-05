$import mem
$import w
$import w.ast
$import w.bytecode
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.types
$import w.vm

fn expect(want string) {
	println('@@want ${want}')
}

fn run_src(src string, al mem.Allocator) string {
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	assert lx.errors.len == 0
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	env := w.BuildEnv{}
	fs.env = &env
	ct := cat.make(
		types_reg: ts
		facts:     fs
		allocator: al
	)
	ct.pre_parse(include_builtin: true) or { panic(err.msg()) }
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	assert pr.errors.len == 0
	ct.finalize(code_ast)
	assert code_ast.errors.len == 0
	memory :: vm.new_memory(ts, al)
	cp := vm.make_compiler(vm.CompilerConfig{
		facts:     fs
		memory:    memory
		types_reg: ts
		allocator: al
	})
	cp.init(.script)
	cp.compile(code_ast) or { panic('compile error: ${err.msg()}') }
	for _, e in cp.errors {
		eprintln('compile error: ${e.text}')
	}
	assert cp.errors.len == 0
	machine := vm.make(
		memory:    memory
		types_reg: ts
		facts:     fs
		allocator: al
	)
	machine.run(bytecode.Closure{
		fun: bytecode.Fn{
			chunk:          cp.chunk()
			name:           w.c_program_fn_ident
			num_locals:     cp.get_peak_symbol_definitions()
			uses_context:   cp.uses_context()
			data_size:      cp.frame_data_size()
			context_offset: cp.frame_context_offset()
		}
	}) or {
		panic('runtime error: ${err.msg()}')
	}
	for _, e in machine.errors {
		eprintln('runtime error: ${e.text}')
	}
	assert machine.errors.len == 0
	return ''
}

fn run_src_rt_err(src string, al mem.Allocator) string {
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	assert lx.errors.len == 0
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	env := w.BuildEnv{}
	fs.env = &env
	ct := cat.make(
		types_reg: ts
		facts:     fs
		allocator: al
	)
	ct.pre_parse(include_builtin: true) or { panic(err.msg()) }
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	assert pr.errors.len == 0
	ct.finalize(code_ast)
	assert code_ast.errors.len == 0
	memory :: vm.new_memory(ts, al)
	cp := vm.make_compiler(vm.CompilerConfig{
		facts:     fs
		memory:    memory
		types_reg: ts
		allocator: al
	})
	cp.init(.script)
	cp.compile(code_ast) or { panic('compile error: ${err.msg()}') }
	assert cp.errors.len == 0
	machine := vm.make(
		memory:    memory
		types_reg: ts
		facts:     fs
		allocator: al
	)
	machine.run(bytecode.Closure{
		fun: bytecode.Fn{
			chunk:          cp.chunk()
			name:           w.c_program_fn_ident
			num_locals:     cp.get_peak_symbol_definitions()
			uses_context:   cp.uses_context()
			data_size:      cp.frame_data_size()
			context_offset: cp.frame_context_offset()
		}
	}) or {
		return err.msg()
	}
	assert machine.errors.len > 0
	return machine.errors[0].text
}

fn batch_src(srcs []string) string {
	out := ''
	for i, s in srcs {
		if i == 0 {
			out = s
		} else {
			out = '${out}\n${s}'
		}
	}
	return out
}

fn batch_want(wants []string) string {
	out := ''
	for i, x in wants {
		if i == 0 {
			out = x
		} else {
			out = '${out}|${x}'
		}
	}
	return out
}

fn main() {
	arena := mem.make_arena(cap: 536870912)
	al := arena.allocator()

	srcs := []string{@allocator: al}
	wants := []string{@allocator: al}

	// float literals
	srcs << 'println(3.14)'
	wants << '3.14'
	srcs << 'println(1e3)'
	wants << '1000.0'
	srcs << 'println(2.5e-2)'
	wants << '0.025'
	srcs << 'println(1_000.5)'
	wants << '1000.5'

	// float arithmetic
	srcs << 'x5 := 1.5\nprintln(x5 * 2)'
	wants << '3.0'
	srcs << 'println(7.0 / 2.0)'
	wants << '3.5'
	srcs << 'println(1 + 2.0)'
	wants << '3.0'
	srcs << 'println(1.0 / 0.0)'
	wants << '+inf'
	srcs << 'println(-2.5)'
	wants << '-2.5'

	// comparisons
	srcs << 'println(2.5 > 2.4)'
	wants << 'true'
	srcs << 'println(1.5 < 2)'
	wants << 'true'
	srcs << 'println(1.0 == 1)'
	wants << 'true'
	srcs << 'println(1.0 != 1.5)'
	wants << 'true'

	srcs << 'sum15 := 0.0\nfor i15 := 0; i15 < 4; i15++ {\n\tsum15 = sum15 + 0.25\n}\nprintln(sum15)'
	wants << '1.0'

	run_src(batch_src(srcs), al)
	expect(batch_want(wants))

	run_src('fn half(f f64) f64 {\n\treturn f / 2.0\n}\n\nfn main() {\n\tprintln(half(5.0))\n}', al)
	expect('2.5')

	assert run_src_rt_err('println(5.5 % 2.0)', al) == 'modulo needs integer operands'

	println('ok')
	arena.free()
}
