module cat

// import w
import w.ast
import w.facts as _
import w.types

$if time_cat ? || time_all ? {
	import time
}

pub fn (mut c Cat) complete_types(mut program ast.AST, config FinalizeConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('> cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	c.facts.reset_key()
	for mut stmt in program.body {
		c.complete_types_stmt(mut stmt, config)!
	}
}

pub fn (mut c Cat) complete_types_expr(mut expr ast.Expr, config FinalizeConfig) ! {
	c.facts.scope_enter(expr)
	defer { c.facts.scope_leave(expr) }
	match mut expr {
		ast.FnExpr {
			mut block := expr.body as ast.BlockStmt
			for mut stmt in block.body {
				c.complete_types_stmt(mut stmt, config)!
			}
		}
		ast.InfixExpr {
			c.complete_types_expr(mut expr.left, config)!
			c.complete_types_expr(mut expr.right, config)!
		}
		ast.MemberExpr {
			c.complete_types_expr(mut expr.left, config)!
		}
		ast.CallExpr {
			callee := expr.callee
			// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
			if callee is ast.MemberExpr {
				if callee.left is ast.IdentExpr {
					key := c.facts.key // ScopeKey.from_id(expr.scope_id)
					ident_left := (callee.left as ast.IdentExpr).value
					var_opt, _ := c.facts.find_var(ident_left, key)
					if var_opt != none {
						type := var_opt.type
						if type is types.Struct {
							expr.args << callee.left
						}
					}
				}
			}
		}
		else {}
	}
}

pub fn (mut c Cat) complete_types_stmt(mut stmt ast.Stmt, config FinalizeConfig) ! {
	match mut stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt {}
		ast.BlockStmt {
			for mut stm in stmt.body {
				c.complete_types_stmt(mut stm, config)!
			}
		}
		ast.ExprStmt {
			c.complete_types_expr(mut stmt.expr, config)!
		}
		ast.IfStmt {
			c.complete_types_expr(mut stmt.cond, config)!
			c.complete_types_stmt(mut stmt.body, config)!
			for mut elif in stmt.elseif {
				c.complete_types_expr(mut elif.cond, config)!
				c.complete_types_stmt(mut elif.body, config)!
			}
			if mut el := stmt.else {
				c.complete_types_stmt(mut el, config)!
			}
		}
		ast.ForStmt {
			if mut init := stmt.init {
				c.complete_types_stmt(mut init, config)!
			}
			if mut cond := stmt.cond {
				c.complete_types_expr(mut cond, config)!
			}
			if mut incr := stmt.incr {
				c.complete_types_expr(mut incr, config)!
			}
			c.complete_types_stmt(mut stmt.body, config)!
		}
		ast.DeclStmt {
			c.complete_types_decl_stmt(mut stmt, config)!
		}
		ast.StructDeclStmt {
			for mut field in stmt.fields {
				if mut def := field.default {
					c.complete_types_expr(mut def, config)!
				}
			}
		}
		ast.AssertStmt {
			c.complete_types_expr(mut stmt.expr, config)!
		}
		ast.PrintStmt {
			c.complete_types_expr(mut stmt.expr, config)!
		}
		ast.ReturnStmt {
			if mut rv := stmt.expr {
				c.complete_types_expr(mut rv, config)!
			}
		}
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
}

pub fn (mut c Cat) complete_types_decl_stmt(mut decl_stmt ast.DeclStmt, config FinalizeConfig) ! {
	mut facts := c.facts
	mut scope := facts.scope(facts.key)

	var_ident := decl_stmt.ident
	var_value := decl_stmt.value
	// var_scope_id := decl_stmt.scope_id

	mut type_opt, _ := facts.find_type(var_ident, facts.key)
	if type_opt != none {
		if type_opt is types.FnType {
			// NOTE: function types are handled in p.fn_expr ...
			c.complete_types_expr(mut decl_stmt.value, config)!
			return
		}
		return error('(${@FILE_LINE}) variable "${var_ident}" already declared as type "${type_opt.type_name()}"')
	}
	// x := <type ident>{[key: <expr>]}
	if var_value is ast.StructInitExpr {
		// dump(var_value)
		struct_ident := var_value.type_ident
		type_type, scope_def := facts.find_type_or_error(struct_ident, facts.key) or {
			panic('NOTE: this should never happen - all types should have been resolved at this point')
		}
		assert type_type is types.Struct
		var := types.Var{
			// pos: node.pos
			ident: var_ident
			type:  types.TRef{
				scope_id: scope_def.name
				ident:    struct_ident
			}
		}
		scope.insert(var_ident, var) or { panic(err) }
	} else if var_value is ast.IntegerLitExpr {
		var := types.Var{
			// pos: node.pos
			ident: var_ident
			type:  types.primitive(.int)
		}
		scope.insert(var_ident, var) or { panic(err) }
	} else if var_value is ast.FnExpr {
		if !var_value.is_method {
			var := types.Var{
				// pos: node.pos
				ident: var_ident
				type:  var_value.type()
			}
			scope.insert(var_ident, var) or { panic(err) }
		}
	}
	// dump(var_ident)
	// dump(var_scope_id)
	// dump(var_value)
	// panic('TODO:\n${var_value}')
	c.complete_types_expr(mut decl_stmt.value, config)!
}
