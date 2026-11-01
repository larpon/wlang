$import mem
$import w
$import w.ast
$import w.token

fn main() {
	arena := mem.make_arena(cap: 262144)
	al := arena.allocator()
	code_ast := ast.new_ast(al)

	e0 := code_ast.expr(ast.c_nothing)
	assert e0.kind == .error_expr
	s0 := code_ast.stmt(ast.c_nothing)
	assert s0.kind == .error_stmt

	// build `x := 1 + 2` by hand
	one := code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .integer
				value:    '1'
			}
		}
	})
	two := code_ast.make_expr(ast.Expr{
		kind: .basic_lit
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .integer
				value:    '2'
			}
		}
	})
	pos := w.Pos{line: 1}
	op := token.make(.plus, '+', pos)
	sum := code_ast.make_expr(ast.Expr{
		kind: .infix
		data: ast.ExprData{
			infix: ast.InfixData{
				left:     one
				right:    two
				operator: op
			}
		}
	})
	decl := code_ast.make_stmt(ast.Stmt{
		kind: .decl
		data: ast.StmtData{
			decl: ast.DeclData{
				ident:    'x'
				scope_id: 'global'
				value:    sum
			}
		}
	})
	code_ast.body << decl
	assert code_ast.body.len == 1

	got := code_ast.stmt(decl)
	assert got.kind == .decl
	assert got.data.decl.ident == 'x'
	vsum := code_ast.expr(got.data.decl.value)
	assert vsum.kind == .infix
	assert vsum.data.infix.operator.kind == .plus
	assert code_ast.expr(vsum.data.infix.left).data.lit.value == '1'
	assert code_ast.expr(vsum.data.infix.right).data.lit.value == '2'

	// set_expr replaces in place
	code_ast.set_expr(two, ast.Expr{
		kind: .basic_lit
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .integer
				value:    '42'
			}
		}
	})
	assert code_ast.expr(vsum.data.infix.right).data.lit.value == '42'

	base := code_ast.make_expr(ast.Expr{
		kind: .ident
		data: ast.ExprData{
			ident: ast.IdentData{value: 'obj', scope_id: 'global'}
		}
	})
	mem1 := code_ast.make_expr(ast.Expr{
		kind: .member
		data: ast.ExprData{
			ident: ast.IdentData{left: base, value: 'field'}
		}
	})
	grp := code_ast.make_expr(ast.Expr{
		kind: .group
		data: ast.ExprData{
			group: ast.GroupData{left: mem1}
		}
	})
	mem2 := code_ast.make_expr(ast.Expr{
		kind: .member
		data: ast.ExprData{
			ident: ast.IdentData{left: grp, value: 'deeper'}
		}
	})
	lm := code_ast.left_most(mem2)
	assert code_ast.expr(lm).data.ident.value == 'obj'

	// struct init with kvs + fn expr with params
	kvs := []ast.KeyValue{@allocator: al}
	kvs << ast.KeyValue{key: base, value: one}
	sinit := code_ast.make_expr(ast.Expr{
		kind: .struct_init
		data: ast.ExprData{
			struct_ini: ast.StructInitData{value: 'Point', kvs: kvs}
		}
	})
	si := code_ast.expr(sinit)
	assert si.data.struct_ini.kvs.len == 1
	assert si.data.struct_ini.value == 'Point'

	params := []ast.FnParam{@allocator: al}
	params << ast.FnParam{ident: 'a', tid: 0}
	params << ast.FnParam{ident: 'b', tid: 0}
	fun := code_ast.make_expr(ast.Expr{
		kind: .fn_expr
		data: ast.ExprData{
			fn: code_ast.add_fn_data(ast.FnExprData{value: 'add', params: params})
		}
	})
	fe := code_ast.expr(fun)
	assert code_ast.fn_data(fe).params.len == 2
	assert code_ast.fn_data(fe).params[1].ident == 'b'

	// errors
	assert code_ast.errors.len == 0
	code_ast.error_at('boom', pos)
	assert code_ast.errors.len > 0
	assert code_ast.errors[0].area == .ast

	arena.free()
	println('ok')
}
