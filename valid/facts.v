module valid

import w.ast
import w.types

const c_default_key = Key{
	m: 'main'
	s: ['module']
}

@[noinit]
pub struct Facts {
mut:
	key Key = c_default_key
pub mut:
	has_main_fn  bool
	scopes       map[string]&types.Scope // = map[string]&types.Scope{}
	struct_decls map[string]ast.StructDeclStmt
	decl_stmts   map[string]ast.DeclStmt
	fn_exprs     map[string]ast.FnExpr
}

pub struct Key { // TODO: rename to ScopeKey ??
pub mut:
	m string
	s []string
}

pub fn (mut k Key) len() int {
	return k.s.len
}

pub fn (mut k Key) pop() string {
	assert k.s.len > 0
	return k.s.pop()
}

pub fn (mut k Key) add(s string) {
	k.s << s
}

pub fn (k Key) str() string {
	return '${k.m}.${k.s.join('.')}'
}

pub fn Facts.new() &Facts {
	return &Facts{
		// id_mod: 'main'
	}
}

pub fn (f &Facts) key(mod_scope ...string) Key {
	if mod_scope.len == 0 {
		return f.key
	}
	mut key := Key{}
	if module_name := mod_scope[0] {
		key.m = module_name
	}
	if mod_scope.len > 2 {
		for i in 1 .. mod_scope.len {
			key.s << mod_scope[i]
		}
	} else {
		key.s = f.key.s.clone()
	}
	return key
}

// pub fn (mut f Facts) new_scope(module_name string, scope_name string, parent &Scope) &Scope {
//   s := f.scopes_mod[module_name]
//     s := types.Scope.new(module_name, scope_name, parent)
//     f.scopes << s
// 		f.scopes_mod[module_name] = s
// 		s
//
// }
//
pub fn (mut f Facts) scope(key Key) &types.Scope {
	k := key.str()
	return f.scopes[k] or {
		s := types.Scope.new(key.s.join('.'))
		eprintln('> new scope ${k} (${ptr_str(s)})')
		f.scopes[k] = s
		s
	}
}

pub fn (mut f Facts) find_scope(key Key) ?&types.Scope {
	k := key.str()
	return f.scopes[k] or { none }
}

pub fn (f &Facts) find_ident_type(ident string, key Key) ?types.Object {
	mut k := key
	mut scope := f.scopes[k.str()] or { return none }
	mut obj := ?types.Object(none)
	obj = scope.find(ident)
	if obj == none {
		if k.len() > 0 {
			k.pop()
			return f.find_ident_type(ident, k)
		}
	}
	return obj
}

fn (mut f Facts) gather_types(node ast.Node) {
	mut scope := f.scope(f.key)
	// dump(node)
	match node {
		ast.Program {
			for stmt in node.body {
				f.gather_types(stmt)
			}
		}
		ast.Expr {
			if node is ast.FnExpr {
				// dump(node)
				if receiver := node.receiver {
					if obj := scope.find(receiver.ident) {
						if obj is types.Type {
							mut st := obj as types.Struct
							st.methods << types.Method{
								ident: node.ident
								type:  types.FnType{
									// return_type: types.from_ast_type(node.return_type)
								}
							}
							scope.objects[receiver.ident] = types.Type(st)
						}
					}
				}
				if body := node.body {
					// dump('${body.type_name()}')
					block := body as ast.BlockStmt
					for stmt in block.body {
						f.gather_types(ast.Node(stmt))
					}
				}
			}
		}
		ast.Stmt {
			if node is ast.StructDeclStmt {
				mut fields := []types.Field{cap: node.fields.len}
				for field in node.fields {
					fields << types.Field{
						ident: field.ident
						// type:  types.from_ast_type(field.type)
					}
				}
				st := types.Type(types.Struct{
					ident:  node.ident
					fields: fields
					// methods []Method
				})

				scope.insert(node.ident, st) or { panic(err) }
			} else if node is ast.DeclStmt {
				ident := node.ident
				if node.value is ast.FnExpr {
					fn_expr := node.value

					if receiver := fn_expr.receiver {
						f.key.add(receiver.ident)
						f.key.add(ident)
						f.gather_types(ast.Node(ast.Expr(fn_expr)))
						f.key.pop()
						f.key.pop()
					} else {
						f.key.add(ident)
						f.gather_types(ast.Node(ast.Expr(fn_expr)))
						f.key.pop()
					}
					// dump(fn_expr)
				} else if node.value is ast.StructInitExpr {
					// dump(node.value)
					struct_type_ident := (node.value.type as types.Struct).ident
					typ := f.find_ident_type(struct_type_ident, f.key)
					// dump(typ)
					if typ != none {
						var := types.Var{
							// pos: node.pos
							ident: ident
							type:  typ.type()
						}
						// dump(var)
						scope.insert(node.ident, var) or { panic(err) }
					} else {
						panic('(${@FILE_LINE}) can not locate type of "${ident}" from ${f.key}')
					}
				}
			}
		}
	}
}
