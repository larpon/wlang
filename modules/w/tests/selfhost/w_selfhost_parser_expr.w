$import mem
$import w
$import w.ast
$import w.facts
$import w.lexer
$import w.parser
$import w.types

fn parse_expr(src string, code_ast &ast.Ast, al mem.Allocator) ast.ExprId {
	lx := lexer.make(buffer: src.bytes(al), input_id: 0, allocator: al)
	toks := lx.lex_all()
	ts := types.new_types(al)
	fs := facts.new_facts(ts, al)
	pr := parser.make(tokens: toks, code_ast: code_ast, types_reg: ts, facts: fs, allocator: al)
	pr.next() // first forward
	id :: pr.expr(.lowest)
	assert pr.errors.len == 0
	return id
}

fn main() {
	arena := mem.make_arena(cap: 16777216)
	al := arena.allocator()

	// precedence
	a1 := ast.new_ast(al)
	e1 :: a1.expr(parse_expr('1 + 2 * 3', a1, al))
	assert e1.kind == .infix
	assert e1.data.infix.operator.kind == .plus
	assert a1.expr(e1.data.infix.left).data.lit.value == '1'
	rhs :: a1.expr(e1.data.infix.right)
	assert rhs.kind == .infix
	assert rhs.data.infix.operator.kind == .star

	// grouping precedence
	a2 := ast.new_ast(al)
	e2 :: a2.expr(parse_expr('(1 + 2) * 3', a2, al))
	assert e2.data.infix.operator.kind == .star
	assert a2.expr(e2.data.infix.left).kind == .group

	a3 := ast.new_ast(al)
	f :: a3.expr(parse_expr('1.5e2', a3, al))
	assert f.data.lit.lit_kind == .float
	a4 := ast.new_ast(al)
	h :: a4.expr(parse_expr('0xff', a4, al))
	assert h.data.lit.lit_kind == .integer

	a5 := ast.new_ast(al)
	e5 :: a5.expr(parse_expr('-x < 10 && !done', a5, al))
	assert e5.data.infix.operator.kind == .and
	lt :: a5.expr(e5.data.infix.left)
	assert lt.data.infix.operator.kind == .lt
	neg :: a5.expr(lt.data.infix.left)
	assert neg.kind == .prefix
	assert neg.data.prefix.operator.kind == .dash

	a6 := ast.new_ast(al)
	e6 :: a6.expr(parse_expr('obj.field.m(1, 2)', a6, al))
	assert e6.kind == .call
	assert e6.data.call.exprs.len == 2
	assert !e6.data.call.is_receiver_injected
	callee :: a6.expr(e6.data.call.left)
	assert callee.kind == .member
	assert callee.data.ident.value == 'm'

	a7 := ast.new_ast(al)
	e7 :: a7.expr(parse_expr('arr[i][j]', a7, al))
	assert e7.kind == .index
	assert a7.expr(e7.data.index.left).kind == .index

	a8 := ast.new_ast(al)
	e8 :: a8.expr(parse_expr('x += y * 2', a8, al))
	assert e8.kind == .assign
	assert e8.data.infix.operator.kind == .assign
	assert e8.data.infix.src_op.kind == .plus_assign
	compound :: a8.expr(e8.data.infix.right)
	assert compound.kind == .infix
	assert compound.data.infix.operator.kind == .plus
	a9 := ast.new_ast(al)
	e9 :: a9.expr(parse_expr('n++', a9, al))
	assert e9.kind == .assign
	assert e9.data.infix.src_op.kind == .plus_plus
	sum :: a9.expr(e9.data.infix.right)
	assert sum.kind == .infix
	assert sum.data.infix.operator.kind == .plus

	a10 := ast.new_ast(al)
	s :: a10.expr(parse_expr("'hello'", a10, al))
	assert s.data.lit.lit_kind == .string
	assert s.data.lit.value == 'hello'
	assert s.data.lit.delim == "'"
	a11 := ast.new_ast(al)
	r :: a11.expr(parse_expr('`A`', a11, al))
	assert r.data.lit.lit_kind == .rune
	assert r.data.lit.value == 'A'

	a12 := ast.new_ast(al)
	ev :: a12.expr(parse_expr('.red', a12, al))
	assert ev.kind == .enum_value
	assert ev.data.ident.value == 'red'
	a13 := ast.new_ast(al)
	cx :: a13.expr(parse_expr('context', a13, al))
	assert cx.kind == .context_expr
	a14 := ast.new_ast(al)
	nn :: a14.expr(parse_expr('none', a14, al))
	assert nn.kind == .nil_lit
	assert nn.is_none
	a15 := ast.new_ast(al)
	pc :: a15.expr(parse_expr('parse(x)!', a15, al))
	assert pc.kind == .call
	assert pc.data.call.propagate == .error

	// in / !in
	a16 := ast.new_ast(al)
	e16 :: a16.expr(parse_expr('k !in m', a16, al))
	assert e16.kind == .infix
	assert e16.data.infix.operator.kind == .not_in

	a17 := ast.new_ast(al)
	e17 :: a17.expr(parse_expr('f(1, pos: p, len: 2)', a17, al))
	assert e17.kind == .call
	args17 :: e17.data.call.exprs
	assert args17.len == 2 // positional + trailing struct init
	trailing :: a17.expr(args17[1])
	assert trailing.kind == .struct_init
	assert trailing.data.struct_ini.value == w.c_deferred_struct_type_ident
	kvs17 :: trailing.data.struct_ini.kvs
	assert kvs17.len == 2
	kv0 :: kvs17[0]
	assert a17.expr(kv0.key).data.ident.value == 'pos'

	a18 := ast.new_ast(al)
	e18 :: a18.expr(parse_expr('l.make_w_error(msg, pos: pos)', a18, al))
	assert e18.kind == .call
	args18 :: e18.data.call.exprs
	assert args18.len == 2
	assert a18.expr(args18[1]).kind == .struct_init

	arena.free()
	println('ok')
}
