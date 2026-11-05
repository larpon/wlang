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

	srcs << 'a2 := [10, 20, 30]\nprintln(a2[1])\na2 << 40\nprintln(a2.len)\na2[0] = 99\nprintln(a2[0])'
	wants << '20|4|99'

	srcs << 'sum6 := 0\nfor v6 in [1, 2, 3, 4] {\n\tsum6 = sum6 + v6\n}\nprintln(sum6)'
	wants << '10'

	run_src(batch_src(srcs), al)
	expect(batch_want(wants))

	run_src('struct Point {\n\tx int\n\ty int = 10\n}\n\nstruct Counter {\n\tn int\n}\n\nfn (c Counter) plus(d int) int {\n\treturn c.n + d\n}\n\nenum Color {\n\tred\n\tgreen = 5\n\tblue\n}\n\nstruct Item {\n\tv int\n}\n\nfn (i Item) double() int {\n\treturn i.v * 2\n}\n\nfn main() {\n\tp := Point{x: 1}\n\tprintln(p.x)\n\tprintln(p.y)\n\tp.x = 5\n\tprintln(p.x)\n\tc := Counter{n: 40}\n\tprintln(c.plus(2))\n\tcol := Color.green\n\tif col == .green {\n\t\tprintln(\'is-green\')\n\t}\n\tn := match col {\n\t.red { 1 }\n\t.green { 2 }\n\telse { 0 }\n\t}\n\tprintln(n)\n\titems := [Item{v: 3}, Item{v: 4}]\n\tprintln(items[1].double())\n\ttotal := 0\n\tfor i := 0; i < items.len; i++ {\n\t\ttotal = total + items[i].v\n\t}\n\tprintln(total)\n}', al)
	expect('1|10|5|42|is-green|2|8|7')

	println('ok')
	arena.free()
}
