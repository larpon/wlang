module valid

// import w
import w.ast
import w.facts as _ { Facts }
import w.types

$if time_valid ? || time_all ? {
	import time
}

fn complete_types(mut node ast.Node, mut facts Facts, config CheckConfig) ! {
	match mut node {
		ast.Program {
			$if time_valid ? || time_all ? {
				mut sw := time.new_stopwatch()
				defer(fn) { eprintln('> valid types in ${sw.elapsed().debug()}') }
			}
			facts.reset_key()
			for mut stmt in node.body {
				complete_types_stmt(mut stmt, mut facts, config)!
			}
		}
		ast.Stmt {
			complete_types_stmt(mut node, mut facts, config)!
		}
		ast.Expr {
			complete_types_expr(mut node, mut facts, config)!
		}
	}
}

fn complete_types_expr(mut expr ast.Expr, mut facts Facts, config CheckConfig) ! {
	facts.scope_enter(expr)
	defer { facts.scope_leave(expr) }
	match mut expr {
		ast.FnExpr {
			mut block := expr.body as ast.BlockStmt
			for mut stmt in block.body {
				complete_types_stmt(mut stmt, mut facts, config)!
			}
		}
		ast.InfixExpr {
			complete_types_expr(mut expr.left, mut facts, config)!
			complete_types_expr(mut expr.right, mut facts, config)!
		}
		ast.MemberExpr {
			complete_types_expr(mut expr.left, mut facts, config)!
		}
		ast.CallExpr {
			callee := expr.callee
			// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
			if callee is ast.MemberExpr {
				if callee.left is ast.IdentExpr {
					key := facts.key // ScopeKey.from_id(expr.caller)
					ident_left := (callee.left as ast.IdentExpr).value
					obj_opt, _ := facts.find_object(ident_left, key) // TODO: make a find_var() ...
					if obj_opt != none {
						type := obj_opt.type()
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

fn complete_types_stmt(mut stmt ast.Stmt, mut facts Facts, config CheckConfig) ! {
	match mut stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt {}
		ast.BlockStmt {
			for mut stm in stmt.body {
				complete_types_stmt(mut stm, mut facts, config)!
			}
		}
		ast.ExprStmt {
			complete_types_expr(mut stmt.expr, mut facts, config)!
		}
		ast.IfStmt {
			complete_types_expr(mut stmt.cond, mut facts, config)!
			complete_types_stmt(mut stmt.body, mut facts, config)!
			for mut elif in stmt.elseif {
				complete_types_expr(mut elif.cond, mut facts, config)!
				complete_types_stmt(mut elif.body, mut facts, config)!
			}
			if mut el := stmt.else {
				complete_types_stmt(mut el, mut facts, config)!
			}
		}
		ast.ForStmt {
			if mut init := stmt.init {
				complete_types_stmt(mut init, mut facts, config)!
			}
			if mut cond := stmt.cond {
				complete_types_expr(mut cond, mut facts, config)!
			}
			if mut incr := stmt.incr {
				complete_types_expr(mut incr, mut facts, config)!
			}
			complete_types_stmt(mut stmt.body, mut facts, config)!
		}
		ast.DeclStmt {
			complete_types_decl_stmt(stmt, mut facts, config)!
			complete_types_expr(mut stmt.value, mut facts, config)!
		}
		ast.StructDeclStmt {
			for mut field in stmt.fields {
				if mut def := field.default {
					complete_types_expr(mut def, mut facts, config)!
				}
			}
		}
		ast.AssertStmt {
			complete_types_expr(mut stmt.expr, mut facts, config)!
		}
		ast.PrintStmt {
			complete_types_expr(mut stmt.expr, mut facts, config)!
		}
		ast.ReturnStmt {
			if mut rv := stmt.expr {
				complete_types_expr(mut rv, mut facts, config)!
			}
		}
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
}

fn complete_types_decl_stmt(decl_stmt ast.DeclStmt, mut facts Facts, config CheckConfig) ! {
	// pub fn (mut p Parser) var_instance(node ast.Node) ! {
	mut scope := facts.scope(facts.key)

	var_ident := decl_stmt.ident
	var_value := decl_stmt.value
	// var_scope_id := decl_stmt.scope

	mut obj_opt, _ := facts.find_object(var_ident, facts.key)
	if obj_opt != none {
		if obj_opt is types.Type {
			if obj_opt is types.FnType {
				// NOTE: function types are handled in p.fn_expr ...
				return
			}
		}
		return error('(${@FILE_LINE}) variable "${var_ident}" already declared as type "${obj_opt.type()}"')
	}
	// x := <type ident>{[key: <expr>]}
	if var_value is ast.StructInitExpr {
		// dump(var_value)
		struct_ident := var_value.type_ident
		type_opt, _ := facts.find_type(struct_ident, facts.key) // TODO: find_type_or_error(...) ??
		type := if type_opt != none {
			type_opt
		} else {
			panic('NOTE: this should never happen - all types should have been resolved at this point')
		}
		// type := obj.type()
		var := types.Var{
			// pos: node.pos
			ident: var_ident
			type:  type
		}
		scope.insert(var_ident, var) or { panic(err) }
		return
	} else if var_value is ast.IntegerLitExpr {
		var := types.Var{
			// pos: node.pos
			ident: var_ident
			type:  types.primitive(.int)
		}
		scope.insert(var_ident, var) or { panic(err) }
		return
	} else if var_value is ast.FnExpr {
		if !var_value.is_method {
			var := types.Var{
				// pos: node.pos
				ident: var_ident
				type:  var_value.type()
			}
			scope.insert(var_ident, var) or { panic(err) }
		}
		return
	}
	// dump(var_ident)
	// dump(var_scope_id)
	// dump(var_value)
	// dump(p.config.source.bytestr())
	// panic('TODO:\n${var_value}')
}
