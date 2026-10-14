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
	dl := '$'

	srcs := []string{@allocator: al}
	wants := []string{@allocator: al}

	// simple value interpolation
	srcs << 'x1 := 6\nprintln(\'v=${dl}{x1 * 7}\')'
	wants << 'v=42'
	srcs << 'name2 := \'w\'\nprintln(\'hi ${dl}{name2}!\')'
	wants << 'hi w!'
	srcs << 'ok3 := 2 > 1\nprintln(\'ok=${dl}{ok3}\')'
	wants << 'ok=true'

	// several
	srcs << 'a4 := 1\nb4 := 2\nprintln(\'${dl}{a4}+${dl}{b4}=${dl}{a4 + b4}\')'
	wants << '1+2=3'
	srcs << 'n5 := 9\nprintln(\'${dl}{n5}\')'
	wants << '9'

	// nested
	srcs << 'fn twice(n int) int {\n\treturn n * 2\n}\nprintln(\'t=${dl}{twice(21)}\')'
	wants << 't=42'
	srcs << 'arr7 := [10, 20, 30]\nprintln(\'len=${dl}{arr7.len} first=${dl}{arr7[0]}\')'
	wants << 'len=3 first=10'

	srcs << 'w8 := \'x\'\nprintln(\'${dl}{if w8 == \'x\' { \'yes\' } else { \'no\' }}\')'
	wants << 'yes'

	run_src(batch_src(srcs), al)
	expect(batch_want(wants))

	arena.free()
	println('interp pipeline done')
}
