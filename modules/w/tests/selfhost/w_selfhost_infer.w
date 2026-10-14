$import mem
$import w.ast
$import w.facts
$import w.infer
$import w.lexer
$import w.parser
$import w.types

fn infer_kind(src string, al mem.Allocator) types.TypeRec {
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	inf := infer.make_infer(fs, ts)
	last := code_ast.stmt(code_ast.body[code_ast.body.len - 1])
	tid := inf.infer_type_from_expr(code_ast, 'global', last.data.es.expr) or { return types.TypeRec{kind: .err} }
	return ts.get(tid)
}

fn main() {
	arena := mem.make_arena(cap: 1048576)
	al := arena.allocator()

	r1 := infer_kind('1 + 2', al)
	assert r1.kind == .primitive
	assert r1.data.prim.prim == .untyped_int

	r2 := infer_kind('1 < 2', al)
	assert r2.kind == .primitive
	assert r2.data.prim.prim == .untyped_bool

	r3 := infer_kind("'hi'", al)
	assert r3.kind == .string_type

	r4 := infer_kind('[1, 2, 3]', al)
	assert r4.kind == .array

	r5 := infer_kind('3.5 + 1', al)
	assert r5.kind == .primitive
	assert r5.data.prim.prim == .untyped_float

	println('infer OK')
	arena.free()
}
