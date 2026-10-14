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

	srcs << 'println(1 + 2 * 3)'
	wants << '7'
	srcs << 'println((1 + 2) * 3)'
	wants << '9'
	srcs << 'println(10 % 3)'
	wants << '1'

	srcs << 'x4 := 5\nx4 = x4 + 2\nx4 += 3\nprintln(x4)'
	wants << '10'

	srcs << 'x5 := 15\nif x5 > 20 {\n\tprintln(\'big\')\n} else if x5 > 10 && x5 < 20 {\n\tprintln(\'mid\')\n} else {\n\tprintln(\'small\')\n}'
	wants << 'mid'

	srcs << 'label6 := if 2 > 1 { \'yes\' } else { \'no\' }\nprintln(label6)'
	wants << 'yes'

	srcs << 'n7 := 0\nfor i7 := 0; i7 < 5; i7++ {\n\tn7 = n7 + i7\n}\nprintln(n7)'
	wants << '10'
	srcs << 'n8 := 0\nfor n8 < 4 {\n\tn8 = n8 + 1\n}\nprintln(n8)'
	wants << '4'
	srcs << 'sum9 := 0\nfor k9 in 0..4 {\n\tsum9 = sum9 + k9\n}\nprintln(sum9)'
	wants << '6'

	run_src(batch_src(srcs), al)
	expect(batch_want(wants))

	run_src('fn add(a int, b int) int {\n\treturn a + b\n}\n\nfn twice(n int) int {\n\treturn add(n, n)\n}\n\nfn main() {\n\tprintln(twice(21))\n}', al)
	expect('42')

	run_src('fn fib(n int) int {\n\tif n < 2 {\n\t\treturn n\n\t}\n\treturn fib(n - 2) + fib(n - 1)\n}\n\nfn main() {\n\tprintln(fib(10))\n}', al)
	expect('55')

	println('ok')
	arena.free()
}
