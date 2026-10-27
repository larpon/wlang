$import mem
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn parse_prog(src string, al mem.Allocator) &ast.Ast {
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.parse()
	assert pr.errors.len == 0
	return code_ast
}

fn main() {
	arena := mem.make_arena(cap: 16777216)
	al := arena.allocator()

	a1 := parse_prog('@[params]\nstruct Opts {\n\twidth  int = 800\n\theight int\n\ttitle  string\n}\n\nunion Number {\n\ti int\n\tf f32\n}', al)
	assert a1.body.len == 2
	sd := a1.stmt(a1.body[0])
	assert sd.kind == .struct_decl
	assert a1.struct_decl_data(sd).ident == 'Opts'
	assert !a1.struct_decl_data(sd).is_union
	assert a1.struct_decl_data(sd).struct_fields.len == 3
	assert a1.struct_decl_data(sd).struct_fields[0].ident == 'width'
	assert a1.struct_decl_data(sd).struct_fields[0].default_id != ast.c_nothing
	assert a1.struct_decl_data(sd).struct_fields[1].default_id == ast.c_nothing
	assert !a1.struct_decl_data(sd).attributes.is_empty()
	assert a1.struct_decl_data(sd).attributes.has('params')
	assert a1.struct_decl_data(sd).attributes[0].ident == 'params'
	ud := a1.stmt(a1.body[1])
	assert a1.struct_decl_data(ud).is_union
	assert a1.struct_decl_data(ud).struct_fields.len == 2

	a2 := parse_prog('enum Size as u32 {\n\tsmall = 1\n\tmedium\n\tbig = 500\n}', al)
	ed := a2.stmt(a2.body[0])
	assert ed.kind == .enum_decl
	assert a2.enum_decl_data(ed).ident == 'Size'
	assert a2.enum_decl_data(ed).as_prim == .u32
	assert a2.enum_decl_data(ed).enum_fields.len == 3
	assert a2.enum_decl_data(ed).enum_fields[0].value_id != ast.c_nothing
	assert a2.enum_decl_data(ed).enum_fields[1].value_id == ast.c_nothing

	a3 := parse_prog('alias Builder = []u8', al)
	ad := a3.stmt(a3.body[0])
	assert ad.kind == .alias_decl
	assert ad.data.alias_decl.ident == 'Builder'

	a4 := parse_prog('p := Point{x: 1, y: Inner{n: 2}}', al)
	pd := a4.stmt(a4.body[0])
	pi := a4.expr(pd.data.decl.value)
	assert pi.kind == .struct_init
	assert pi.data.struct_ini.value == 'Point'
	assert pi.data.struct_ini.kvs.len == 2

	a5 := parse_prog('a := [1, 2, 3]\nb := []int{len: 4, cap: 8, init: 0}\nc := [4]u8{init: 7}', al)
	av := a5.expr(a5.stmt(a5.body[0]).data.decl.value)
	assert av.kind == .array_init
	assert av.data.array_ini.exprs.len == 3
	bv := a5.expr(a5.stmt(a5.body[1]).data.decl.value)
	assert bv.data.array_ini.len_id != ast.c_nothing
	assert bv.data.array_ini.cap_id != ast.c_nothing
	assert bv.data.array_ini.init_id != ast.c_nothing
	cv := a5.expr(a5.stmt(a5.body[2]).data.decl.value)
	assert cv.data.array_ini.is_fixed
	assert cv.data.array_ini.init_id != ast.c_nothing

	a6 := parse_prog('m := #{1: 10, 2: 20}\nem := #[int]string{}', al)
	mv := a6.expr(a6.stmt(a6.body[0]).data.decl.value)
	assert mv.kind == .map_init
	assert mv.data.map_ini.kvs.len == 2
	ev := a6.expr(a6.stmt(a6.body[1]).data.decl.value)
	assert ev.data.map_ini.kvs.len == 0
	assert ev.data.map_ini.key_tid != types.c_tid_nothing

	a7 := parse_prog("n := match s {\n\t'one' { 1 }\n\t'two' { 2 }\n\telse { 0 }\n}", al)
	nv := a7.expr(a7.stmt(a7.body[0]).data.decl.value)
	assert nv.kind == .if_expr
	assert nv.data.if.match_expr != ast.c_nothing
	assert nv.data.if.elseif.len == 1
	assert nv.data.if.else_id != ast.c_nothing
	fc := a7.expr(nv.data.if.cond)
	assert fc.kind == .infix
	assert fc.data.infix.operator.kind == .eq

	a8 := parse_prog('cb := fn (a int) int {\n\treturn a\n}\ncl := fn [x, y] () int {\n\treturn x + y\n}', al)
	fn8 := a8.expr(a8.stmt(a8.body[0]).data.decl.value)
	assert fn8.kind == .fn_expr
	assert a8.fn_data(fn8).is_anonymous
	assert !a8.fn_data(fn8).is_method
	assert a8.fn_data(fn8).params.len == 1
	cl8 := a8.expr(a8.stmt(a8.body[1]).data.decl.value)
	assert a8.fn_data(cl8).is_anonymous
	assert a8.fn_data(cl8).captures.len == 2

	a9 := parse_prog('struct Pt {\n\tx int\n}\n\nfn (p &Pt) get() int {\n\treturn p.x\n}', al)
	m9 := a9.expr(a9.stmt(a9.body[1]).data.decl.value)
	assert a9.fn_data(m9).is_method
	assert !a9.fn_data(m9).is_anonymous
	assert a9.fn_data(m9).params.len == 1

	a10 := parse_prog('struct Pt {\n\tx int\n}\n\nfn (a &Pt) == (b &Pt) bool {\n\treturn a.x == b.x\n}', al)
	m10 := a10.expr(a10.stmt(a10.body[1]).data.decl.value)
	assert a10.fn_data(m10).is_method
	assert a10.fn_data(m10).value == '=='
	assert a10.fn_data(m10).params.len == 2

	a11 := parse_prog('fn boot() int {\n\treturn 24\n}()', al)
	s11 := a11.stmt(a11.body[0])
	assert s11.kind == .expr_stmt
	assert a11.expr(s11.data.es.expr).kind == .call

	arena.free()
	println('ok')
}
