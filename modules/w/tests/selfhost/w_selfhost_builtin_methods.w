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

// Builtin methods on primitive values through FULL self-hosted pipeline

fn expect(want string) {
	println('@@want ${want}')
}

fn run_src(src string, arena &mem.Arena) string {
	arena.reset()
	al := arena.allocator()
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
	for _, e in code_ast.errors {
		eprintln('cat error: ${e.text}')
	}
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
	arena := mem.make_arena(cap: 268435456)
	dl := '$'

	srcs := []string{}
	wants := []string{}

	// str() on every primitive kind
	srcs << 'n1 := 42\nprintln(n1.str())'
	wants << '42'
	srcs << 'b2 := 1 > 2\nprintln(b2.str())'
	wants << 'false'

	// string methods
	srcs << 's4 := \'hello\'\nprintln(s4.substr(1, 4))'
	wants << 'ell'
	srcs << 's5 := \'abc\'\nprintln(s5.at(1))'
	wants << '98'
	srcs << 's6 := \'123\'\nprintln(s6.int() + 1)'
	wants << '124'
	srcs << 's7 := \'\'\nprintln(s7.is_empty())'
	wants << 'true'
	srcs << 's8 := \'wlang\'\nprintln(s8.starts_with(\'wl\'))'
	wants << 'true'
	srcs << 's9 := \'wlang\'\nprintln(s9.ends_with(\'ng\'))'
	wants << 'true'
	srcs << 's10 := \'wlang\'\nprintln(s10.ends_with(\'x\'))'
	wants << 'false'

	// array pop mutates through the handle
	srcs << 'arr11 := [1, 2, 3]\nlast11 := arr11.pop()\nprintln(\'${dl}{last11} ${dl}{arr11.len}\')'
	wants << '3 2'

	// int (u8) classification helpers + ascii_str
	srcs << 'c12 := 55\nprintln(c12.is_digit())'
	wants << 'true'
	srcs << 'c13 := 97\nprintln(\'${dl}{c13.is_letter()} ${dl}{c13.ascii_str()}\')'
	wants << 'true a'
	srcs << 'c14 := 32\nprintln(c14.is_space())'
	wants << 'true'

	// builtin call in an expression position, chained through interpolation
	srcs << 's15 := \'ab\'\nprintln(\'${dl}{s15.substr(0, 1)}-${dl}{s15.at(1)}\')'
	wants << 'a-98'

	run_src(batch_src(srcs), &arena)
	expect(batch_want(wants))

	arena.free()
	println('builtin methods done')
}
