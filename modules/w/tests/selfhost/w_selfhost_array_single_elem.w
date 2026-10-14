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
	memory := vm.new_memory(ts, al)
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

fn main() {
	arena := mem.make_arena(cap: 268435456)
	al := arena.allocator()
	run_src('a := [10]\nprintln(a.len)\nprintln(a[0])', al)
	expect('1|10')
	println('ok')
	arena.free()
}
