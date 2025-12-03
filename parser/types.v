module parser

import w
import w.ast
import w.types

pub fn (mut p Parser) fn_type() !types.FnType {
	// Prefix/NUD
	p.expect(.lpar) or {
		return error('(${@FILE_LINE}) failed parsing function type: ${err.msg()}')
	}
	mut parameters := []types.Parameter{}
	for p.cur().kind != .rpar {
		if p.peek(1).kind == .ident {
			p.match(.ident) // Ignore identifiers
		}

		type := p.type()
		parameters << types.Parameter{
			ident: '??TODO??'
			type:  type
		}
		// TODO: limit amount of arguments!?
		if p.match(.comma) {
			continue
		}
		break
	}

	p.expect(.rpar) or {
		return error('(${@FILE_LINE}) could not parse end of function type expression ${err.msg()}')
	}

	mut return_type := types.Type(types.Void(0)) // TODO: have a constant
	if p.cur().kind in [.ident, .key_fn] {
		return_type = p.type()
	}

	return types.FnType{
		params:      parameters
		return_type: return_type
	}
}

pub fn (mut p Parser) type() types.Type {
	pos := p.cur().pos()
	// If the type is a function
	if p.match(.key_fn) {
		return p.fn_type() or { return p.error_type('(${@FILE_LINE}) ${err.msg()}', pos: pos) }
	}

	mut type := w.Type.unknown
	// Prefix/NUD
	primitive_type := p.cur()
	if p.match(.ident) {
		if primitive_type.lexeme.starts_with_capital() {
			return types.primitive(.struct)
		} else {
			type = w.Type.from(primitive_type.lexeme) or {
				// return p.types.get_ident(primitive_type.lexeme) or {
				return p.error_type('(${@FILE_LINE}) primitive type conversion of "${primitive_type.lexeme}" failed.',
					pos: pos
				)
				// }
			}
		}
	} else if p.match(.string) {
		type = .string
	} else {
		return p.error_type('(${@FILE_LINE}) could not parse primitive type from "${p.cur().kind}". Use, for example, `var int` instead of just `var`.',
			pos: pos
		)
	}

	return types.Primitive{
		type: type
		// TODO: size
	}
}

// pub fn (mut p Parser) register_type(ident string, w_type w.Type) {
// 	match w_type {
// 		.struct {
// 			p.types.register_ident(ident, ast.Type.user(ident, w_type))
// 		}
// 		else {
// 			p.types.register_ident(ident, ast.Type.primitive(w_type))
// 		}
// 	}
// }

pub fn (mut p Parser) type_from_expr(expr ast.Expr) types.Type {
	return match expr {
		ast.ErrorExpr {
			types.Err{
				value: expr.value
			}
		}
		ast.BoolLitExpr {
			types.primitive(.bool)
		}
		ast.IntegerLitExpr {
			types.primitive(.int)
		}
		ast.FloatLitExpr {
			types.primitive(.f64)
		}
		ast.StringExpr {
			types.primitive(.string)
		}
		ast.StructInitExpr {
			types.Struct{
				ident: expr.type_ident
			}
		}
		ast.ArrayInitExpr {
			expr.type
		}
		ast.MapInitExpr {
			expr.value_type // TODO: key value pair types???
		}
		ast.IdentExpr {
			if expr.value.starts_with_capital() {
				types.primitive(.struct)
			} else {
				types.Err{
					value: w.WError{
						text: '(${@FILE_LINE}) unknown type for ident "${expr.value}"'
					}
				}
				// p.types.get_ident(expr.value) or { return ast.Type.primitive(.unknown) }
			}
		}
		ast.InfixExpr {
			// <left> +/-/>/< <right>
			mut typ := types.Type(types.primitive(.unknown))
			if expr.operator.kind in [.and, .or, .not, .boolean_or_assign, .boolean_and_assign,
				.eq, .ne, .gt, .lt, .ge, .le] {
				typ = types.primitive(.bool)
			} else {
				typ = p.type_from_expr(expr.left)
			}
			typ
		}
		ast.PrefixExpr {
			// !/+/-<right>
			mut typ := types.Type(types.primitive(.unknown))
			if expr.operator.kind == .not {
				typ = types.primitive(.bool)
			} else {
				typ = p.type_from_expr(expr.right)
			}
			typ
		}
		ast.AssignExpr {
			// <left> = <right>
			p.type_from_expr(expr.right)
		}
		ast.CallExpr {
			// <callee>(...)
			p.type_from_expr(expr.callee) // TODO: figure out/check if this is correct
		}
		ast.IndexExpr {
			// <left>[<index>]
			p.type_from_expr(expr.left) // TODO: figure out/check if this is correct
		}
		ast.MemberExpr {
			// <left>.<ident>
			types.primitive(.unknown) // TODO: should be figured out by the types system
		}
		ast.GroupExpr {
			// (<expr>)
			p.type_from_expr(expr.expr) // TODO: figure out/check if this is correct
		}
		ast.FnExpr {
			expr.type()
		}
		// ast.Comment {
		// 	ast.Type.primitive(.comment)
		// }
	}
}

// TODO: should be a separate pass, outside parser, after all types has been resolved. (facts.gather_types??)
// It simply can not succeed in the parser. So instead of having half-assed and incomplete types just collect vars in
// the check/valid step.
// Maybe be able to be a method on facts .. only thing missing is the p.type_from_expr call..
pub fn (mut p Parser) var_instance(node ast.Node) ! {
	// NOTE: this is not done during type collection since type collection is meant for collecting top-level declared
	// types only so if we are parsing a script with no `main()` we ensure only registering the variable when complete
	// type information is available and to avoid having to update type info.
	assert p.mode != .types // variable instances should *not* be collected during top-level type collection, since types can be incomplete

	mut scope := p.scope()
	decl_stmt := (node as ast.Stmt) as ast.DeclStmt

	var_ident := decl_stmt.ident
	var_value := decl_stmt.value
	var_scope_id := decl_stmt.scope

	mut obj_opt, _ := p.facts.find_object(var_ident, p.facts.key)
	if obj_opt != none {
		if obj_opt is types.Type {
			if obj_opt is types.FnType {
				// NOTE: function types are handled in p.fn_expr ...
				return
			}
		}
		return error('(${@FILE_LINE}) expected unknown type for "${var_ident}" but found "${obj_opt.type()}"')
	}
	// x := <type ident>{[key: <expr>]}
	if var_value is ast.StructInitExpr {
		struct_ident := var_value.type_ident
		type_opt, _ := p.facts.find_type(struct_ident, p.facts.key)
		type := if type_opt != none {
			type_opt
		} else {
			mut fields_type := []types.Field{}
			for kv_pair in var_value.fields {
				fields_type << types.Field{
					ident: (kv_pair.key as ast.IdentExpr).value
					type:  p.type_from_expr(kv_pair.value)
				}
			}
			types.Type(types.Struct{
				ident:  struct_ident
				fields: fields_type
			})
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
		var := types.Var{
			// pos: node.pos
			ident: var_ident
			type:  var_value.type()
		}
		scope.insert(var_ident, var) or { panic(err) }
		return
	}
	// dump(var_ident)
	// dump(var_scope_id)
	// dump(var_value)
	// dump(p.config.source.bytestr())
	// panic('TODO')
}
