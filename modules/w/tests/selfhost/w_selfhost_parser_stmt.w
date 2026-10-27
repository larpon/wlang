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

	a1 := parse_prog('x := 1\npi :: 3.14\nn :u8: 255\nq :int= 7', al)
	assert a1.body.len == 4
	d0 := a1.stmt(a1.body[0])
	assert d0.kind == .decl
	assert d0.data.decl.ident == 'x'
	assert d0.data.decl.scope_id == 'global.main'
	d2 := a1.stmt(a1.body[2])
	assert d2.data.decl.ident == 'n'
	assert d2.data.decl.type_hint_tid != types.c_tid_nothing

	a2 := parse_prog('fn add(a int, b int) int {\n\treturn a + b\n}', al)
	assert a2.body.len == 1
	fd := a2.stmt(a2.body[0])
	assert fd.kind == .decl
	assert fd.data.decl.ident == 'add'
	fe := a2.expr(fd.data.decl.value)
	assert fe.kind == .fn_expr
	assert a2.fn_data(fe).params.len == 2
	assert a2.fn_data(fe).params[1].ident == 'b'
	assert a2.fn_data(fe).return_tid != types.c_tid_nothing
	fb := a2.stmt(a2.fn_data(fe).body)
	assert fb.kind == .block
	assert fb.data.block.body.len == 1
	ret := a2.stmt(fb.data.block.body[0])
	assert ret.kind == .return_stmt

	a3 := parse_prog('fn (p &Point) sum() int {\n\treturn p.x\n}', al)
	me := a3.expr(a3.stmt(a3.body[0]).data.decl.value)
	assert a3.fn_data(me).is_method
	assert a3.fn_data(me).params.len == 1
	assert a3.fn_data(me).params[0].ident == 'p'

	// if / else if / else statement
	a4 := parse_prog('fn check(x int) {\n\tif x > 10 {\n\t\tbig := 1\n\t} else if x > 0 {\n\t\tsmall := 1\n\t} else {\n\t\tother := 1\n\t}\n}', al)
	cf := a4.expr(a4.stmt(a4.body[0]).data.decl.value)
	cb := a4.stmt(a4.fn_data(cf).body)
	ifs := a4.stmt(cb.data.block.body[0])
	assert ifs.kind == .expr_stmt
	ife := a4.expr(ifs.data.es.expr)
	assert ife.kind == .if_expr
	assert ife.data.if.elseif.len == 1
	assert ife.data.if.else_id != ast.c_nothing

	a5 := parse_prog('fn loops() {\n\tfor {\n\t\tbreak\n\t}\n\tfor x < 10 {\n\t\tcontinue\n\t}\n\tfor i := 0; i < 5; i++ {\n\t\ty := i\n\t}\n\tfor n in 0..3 {\n\t\tz := n\n\t}\n\tfor k, v in m {\n\t\tw1 := v\n\t}\n}', al)
	lf := a5.expr(a5.stmt(a5.body[0]).data.decl.value)
	lb := a5.stmt(a5.fn_data(lf).body)
	assert lb.data.block.body.len == 5
	f0 := a5.stmt(lb.data.block.body[0])
	assert f0.data.for.style == .while
	assert a5.expr(f0.data.for.cond).data.lit.value == 'true'
	f1 := a5.stmt(lb.data.block.body[1])
	assert f1.data.for.style == .while
	assert f1.data.for.cond != ast.c_nothing
	f2 := a5.stmt(lb.data.block.body[2])
	assert f2.data.for.style == .for
	assert f2.data.for.init != ast.c_nothing
	f3 := a5.stmt(lb.data.block.body[3])
	assert f3.data.for.style == .for_in_range
	assert f3.data.for.ident == 'n'
	f4 := a5.stmt(lb.data.block.body[4])
	assert f4.data.for.style == .for_in_array
	assert f4.data.for.key_ident == 'k'
	assert f4.data.for.ident == 'v'

	brk := a5.stmt(a5.stmt(f0.data.for.stmt_body).data.block.body[0])
	assert brk.kind == .break_stmt

	a6 := parse_prog('fn misc() {\n\tassert 1 == 1\n\tdefer {\n\t\tx := 1\n\t}\n\tdefer(fn) {\n\t\ty := 1\n\t}\n\tpush_context {\n\t\tz := 1\n\t}\n}', al)
	mf := a6.expr(a6.stmt(a6.body[0]).data.decl.value)
	mb := a6.stmt(a6.fn_data(mf).body)
	assert a6.stmt(mb.data.block.body[0]).kind == .assert_stmt
	df1 := a6.stmt(mb.data.block.body[1])
	assert df1.kind == .defer_stmt
	assert !df1.data.defer.defer_fn_mode
	df2 := a6.stmt(mb.data.block.body[2])
	assert df2.data.defer.defer_fn_mode
	assert a6.stmt(mb.data.block.body[3]).kind == .context_push

	a8 := parse_prog('fn ret() int {\n\tdefer {\n\t\tx := $returned\n\t}\n\treturn 1\n}', al)
	rf := a8.expr(a8.stmt(a8.body[0]).data.decl.value)
	rb := a8.stmt(a8.fn_data(rf).body)
	rd := a8.stmt(rb.data.block.body[0])
	assert rd.kind == .defer_stmt
	assert !rd.data.defer.defer_fn_mode
	assert rd.data.defer.uses_returned
	rx := a8.stmt(a8.stmt(rd.data.defer.stmt_body).data.block.body[0])
	assert a8.expr(rx.data.decl.value).data.ident.value == '__w_defer_returned' // w.c_defer_returned_ident

	a7 := parse_prog('fn f1() !int {\n\treturn 1\n}\n\nfn f2() ?string {\n\treturn none\n}\n\nfn f3() ! {\n\treturn\n}', al)
	r1 := a7.expr(a7.stmt(a7.body[0]).data.decl.value)
	assert a7.fn_data(r1).return_tid != ast.c_nothing
	r3 := a7.expr(a7.stmt(a7.body[2]).data.decl.value)
	assert a7.fn_data(r3).return_tid != ast.c_nothing

	arena.free()
	println('ok')
}
