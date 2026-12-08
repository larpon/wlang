$import mem
$import w
$import w.ast
$import w.bytecode.compiler
$import w.bytecode.vm
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn expect(want string) {
	println('@@want ${want}')
}

fn compile_missed(src string, keep_all bool, al mem.Allocator) bool {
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
	filter := &compiler.CompileFilter{
		decls:      #[string][]bool{@allocator: al}
		skipped:    #[int]bool{@allocator: al}
		@allocator: al
	}
	if keep_all {
		for mod_alias, m in fs.modules {
			filter.decls[mod_alias] = []bool{len: m.code_ast.stmts.len, init: true, @allocator: al}
		}
	}
	cp := compiler.make(compiler.Config{
		facts:          fs
		memory:         vm.new_memory(ts, al)
		mode:           .comptime
		compile_filter: filter
		types_reg:      ts
		allocator:      al
	})
	cp.init(.script)
	cp.compile(code_ast) or { panic('compile error: ${err.msg()}') }
	assert cp.errors.len == 0
	return filter.missed
}

fn main() {
	arena := mem.make_arena(cap: 268435456)
	al := arena.allocator()
	src := '\$import strings\n\nfn main() {\n\tsb := strings.new_builder(8, context.@allocator)\n\tsb.write_string(\'x\')\n\tprintln(\'\${sb.len}\')\n}'

	println('${compile_missed(src, false, al)}')

	println('${compile_missed(src, true, al)}')
	expect('true|false')
}
