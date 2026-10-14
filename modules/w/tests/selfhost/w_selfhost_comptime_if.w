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

fn run_src(src string, defines []string, out_al mem.Allocator) string {
	arena := mem.make_arena(cap: 134217728)
	defer {
		arena.free()
	}
	al := arena.allocator()
	return run_src_in(src, defines, al).clone(out_al)
}

fn run_src_in(src string, defines []string, al mem.Allocator) string {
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
	for _, d in defines {
		eq := d.index_u8(`=`)
		if eq > 0 {
			env.defines[d.substr(0, eq, al)] = d.substr(eq + 1, int(d.len), al)
		} else {
			env.defines[d] = 'true'
		}
	}

	ct.finalize(code_ast)
	if code_ast.errors.len > 0 {
		return 'ERR:${code_ast.errors[0].text}'
	}
	memory := vm.new_memory(ts, al)
	cp := vm.make_compiler(vm.CompilerConfig{
		facts:     fs
		memory:    memory
		types_reg: ts
		allocator: al
	})
	cp.init(.script)
	cp.compile(code_ast) or { panic('compile error: ${err.msg()}') }
	if cp.errors.len > 0 {
		return 'ERR:${cp.errors[0].text}'
	}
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

fn join_parts(parts []string) string {
	out := ''
	for _, p in parts {
		out = '${out}${p}'
	}
	return out
}

fn main() {
	arena := mem.make_arena(cap: 33554432)
	al := arena.allocator()
	no_defines := []string{@allocator: al}
	on := []string{@allocator: al}
	on << 'feature'
	off := []string{@allocator: al}
	off << 'feature=false'
	valued := []string{@allocator: al}
	valued << 'level=3'

	only_b := []string{@allocator: al}
	only_b << 'b'

	// `-d feature`: `@d.<key>`
	src_on := join_parts([
		"\$if @d.feature {\n\tprintln('on')\n} \$else {\n\tprintln('off')\n}\n",
		"println('a')\n\$if @d.feature {\n\tprintln('b')\n}\nprintln('c')\n",
		'fn f1() int {\n\t\$if @d.feature {\n\t\treturn 1\n\t}\n\treturn 2\n}\n\nprintln(f1())\n',
		'x1 := \$if @d.feature { 1 } \$else { 2 }\nprintln(x1)',
	])
	run_src(src_on, on, al)
	expect('on|a|b|c|1|1')

	src_none := join_parts([
		"\$if @d.feature {\n\tprintln('on')\n} \$else {\n\tprintln('off')\n}\n",
		"println('a')\n\$if @d.feature {\n\tprintln('b')\n}\nprintln('c')\n",
		"\$if @d.a {\n\tprintln('A')\n} \$else \$if @d.b {\n\tprintln('B')\n} \$else {\n\tprintln('C')\n}\n",
		"\$if @os.notanos {\n\tprintln('yes')\n} \$else {\n\tprintln('no')\n}\n",
		"\$if @arch.notanarch {\n\tprintln('yes')\n} \$else {\n\tprintln('no')\n}\n",
		"\$if !@d.feature {\n\tprintln('not')\n}\n",
		'\$if @os.notanos {\n\tfn pick() int {\n\t\treturn 1\n\t}\n} \$else {\n\tfn pick() int {\n\t\treturn 42\n\t}\n}\n\nprintln(pick())\n',
		'fn f2() int {\n\t\$if @d.feature {\n\t\treturn 1\n\t}\n\treturn 2\n}\n\nprintln(f2())\n',
		'x2 := \$if @d.feature { 1 } \$else { 2 }\nprintln(x2)\n',
		'x3 := \$if @d.a { 1 } \$else \$if @d.b { 2 } \$else { 3 }\nprintln(x3)',
	])
	run_src(src_none, no_defines, al)
	expect('off|a|c|C|no|no|not|42|2|2|3')

	// `-d feature=false` and `-d feature=0` are false-y, valued define is true-y
	run_src("\$if @d.feature {\n\tprintln('on')\n} \$else {\n\tprintln('off')\n}", off, al)
	expect('off')
	run_src("\$if @d.level {\n\tprintln('set')\n} \$else {\n\tprintln('unset')\n}", valued, al)
	expect('set')

	src_b := join_parts([
		"\$if @d.a {\n\tprintln('A')\n} \$else \$if @d.b {\n\tprintln('B')\n} \$else {\n\tprintln('C')\n}\n",
		"\$if @d.a && @d.b {\n\tprintln('both')\n} \$else {\n\tprintln('nope')\n}\n",
		"\$if @d.a || @d.b {\n\tprintln('either')\n} \$else {\n\tprintln('nope')\n}\n",
		'x4 := \$if @d.a { 1 } \$else \$if @d.b { 2 } \$else { 3 }\nprintln(x4)',
	])
	run_src(src_b, only_b, al)
	expect('B|nope|either|2')

	bad := run_src("x := 1\n\$if x {\n\tprintln('y')\n}", no_defines, al)
	assert bad.starts_with('ERR:') && bad.contains('resulting value of comptime `\$if` condition is not a bool')

	println('comptime if ok')
	arena.free()
}
