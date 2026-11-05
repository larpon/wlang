$import mem
$import w
$import w.ast
$import w.cat
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn main() {
	arena := mem.make_arena(cap: 268435456)
	al := arena.allocator()
	src := 'struct Pt { x int }
a := Pt{x: 1}
b := Pt{x: 2}
r := a == b'
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	env := w.BuildEnv{}
	fs.env = &env
	ct := cat.make(types_reg: ts, facts: fs, allocator: al)
	ct.pre_parse(include_builtin: true) or { panic(err.msg()) }
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()

	ct.finalize(code_ast,
		stages: int(cat.FinalizeStage.prepare) | int(cat.FinalizeStage.resolve_types) | int(cat.FinalizeStage.checker)
	)

	for _, sid in code_ast.body {
		st := code_ast.stmt(sid)
		if st.kind == .decl && st.data.decl.ident == 'a' {
			ta := code_ast.expr_type(st.data.decl.value)
			assert ta > 0
			assert ts.kind_of(ta) == .struct_type && ts.bare_ident(ta) == 'Pt'
		}
		if st.kind == .decl && st.data.decl.ident == 'r' {
			ve :: code_ast.expr(st.data.decl.value)
			assert ve.kind == .call
			callee :: code_ast.expr(ve.data.call.left)
			assert callee.kind == .member
			assert code_ast.expr(callee.data.ident.left).data.ident.value == 'cmp'
			assert callee.data.ident.value == 'eq_Pt'
		}
	}
	assert ct.rewrite_state.is_cmp_rewritten
	println('resolve_types OK')
	arena.free()
}
