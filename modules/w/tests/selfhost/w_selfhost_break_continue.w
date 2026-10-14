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
	for _, e in pr.errors {
		eprintln('parse error: ${e.text}')
	}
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

	// break in all four loop styles
	srcs << 'n1 := 0\nfor i1 := 0; i1 < 10; i1++ {\n\tif i1 == 3 {\n\t\tbreak\n\t}\n\tn1 = n1 + 1\n}\nprintln(n1)'
	wants << '3'
	srcs << 'n2 := 0\nfor {\n\tn2 = n2 + 1\n\tif n2 == 5 {\n\t\tbreak\n\t}\n}\nprintln(n2)'
	wants << '5'
	srcs << 's3 := 0\nfor k3 in 0..100 {\n\tif k3 == 4 {\n\t\tbreak\n\t}\n\ts3 = s3 + k3\n}\nprintln(s3)'
	wants << '6'
	srcs << 'arr4 := [1, 2, 3, 4]\ns4 := 0\nfor v4 in arr4 {\n\tif v4 == 3 {\n\t\tbreak\n\t}\n\ts4 = s4 + v4\n}\nprintln(s4)'
	wants << '3'

	// continue in all four loop styles
	srcs << 'n5 := 0\nfor i5 := 0; i5 < 6; i5++ {\n\tif i5 % 2 == 0 {\n\t\tcontinue\n\t}\n\tn5 = n5 + i5\n}\nprintln(n5)'
	wants << '9'
	srcs << 'i6 := 0\nn6 := 0\nfor i6 < 6 {\n\ti6 = i6 + 1\n\tif i6 == 2 {\n\t\tcontinue\n\t}\n\tn6 = n6 + i6\n}\nprintln(n6)'
	wants << '19'
	srcs << 's7 := 0\nfor k7 in 0..5 {\n\tif k7 == 2 {\n\t\tcontinue\n\t}\n\ts7 = s7 + k7\n}\nprintln(s7)'
	wants << '8'
	srcs << 'arr8 := [1, 2, 3]\ns8 := 0\nfor v8 in arr8 {\n\tif v8 == 2 {\n\t\tcontinue\n\t}\n\ts8 = s8 + v8\n}\nprintln(s8)'
	wants << '4'

	// nested loops: break/continue bind to the innermost loop
	srcs << 't9 := 0\nfor i9 := 0; i9 < 3; i9++ {\n\tfor j9 := 0; j9 < 10; j9++ {\n\t\tif j9 == 2 {\n\t\t\tbreak\n\t\t}\n\t\tt9 = t9 + 1\n\t}\n}\nprintln(t9)'
	wants << '6'

	run_src(batch_src(srcs), al)
	expect(batch_want(wants))

	arena.free()
	println('break/continue done')
}
