module facts

import w.ast
import w.types

pub const c_default_key = ScopeKey{
	s: ['global', 'main']
}

pub enum Mark {
	used
	unused
}

@[noinit]
pub struct Facts {
pub mut:
	key          ScopeKey = c_default_key
	has_main_fn  bool
	scopes       map[string]&Scope
	struct_decls map[string]ast.StructDeclStmt
	// TODO: used by VM compiler instances... should they live here?
	vm_struct_method_index map[string]int
}

pub struct ScopeKey {
pub mut:
	s []string // TODO: fixed size for speed at some point??
}

pub fn ScopeKey.from_id(string_with_dots string) ScopeKey {
	return ScopeKey{
		s: string_with_dots.split('.')
	}
}

pub fn (mut k ScopeKey) len() int {
	return k.s.len
}

pub fn (mut k ScopeKey) pop() string {
	assert k.s.len > 0
	return k.s.pop()
}

pub fn (mut k ScopeKey) add(s string) {
	k.s << s
}

pub fn (k ScopeKey) str() string {
	return k.s.join('.')
}

pub fn Facts.new() &Facts {
	return &Facts{}
}

pub fn (mut f Facts) scope(key ScopeKey) &Scope {
	k := key.str()
	return f.scopes[k] or {
		s := Scope.new(k)
		f.scopes[k] = s
		s
	}
}

pub fn (mut f Facts) find_scope(key ScopeKey) ?&Scope {
	k := key.str()
	return f.scopes[k] or { none }
}

pub fn (f &Facts) find_object(ident string, key ScopeKey) (?types.Object, &Scope) {
	// eprintln('> facts scope ${key} locating ${ident}...')
	mut k := key
	mut scope := f.scopes[k.str()] or {
		// eprintln('no scope ${k}')
		if k.len() > 0 {
			k.pop()
			// eprintln('> facts scope trying further up in ${k}')
			return f.find_object(ident, k)
		}
		return none, unsafe { nil }
	}
	mut obj := ?types.Object(none)
	obj = scope.find(ident)
	if obj == none {
		if k.len() > 0 {
			k.pop()
			// eprintln('trying further up in ${k}')
			return f.find_object(ident, k)
		}
	}
	// eprintln('found ${ident} from scope ${key}!')
	return obj, scope
}

pub fn (mut f Facts) reset_key() {
	f.key = c_default_key
}

pub fn (mut f Facts) vm_struct_method_index_set(key string, index int) {
	f.vm_struct_method_index[key] = index
}

pub fn (mut f Facts) vm_struct_method_index_get(key string) int {
	return f.vm_struct_method_index[key] or {
		panic('(${@FILE_LINE}) could not find struct method index for "${key}"')
	}
}

pub fn (mut f Facts) mark(node ast.Node, mark Mark) {
	match node {
		ast.Expr {
			match node {
				ast.FnExpr {
					scope_id := node.scope_id()
					$if trace_facts ? {
						call_type := node.call_type()
						eprintln('> facts(mark:${mark}) ${call_type} "${scope_id}"')
					}
					match mark {
						.used {}
						.unused {
							// TODO: update it's type here
							if _ := node.receiver {
								mut skey := ScopeKey.from_id(scope_id)
								skey.pop() // method ident
								struct_ident := skey.pop()
								obj_opt, mut scope := f.find_object(struct_ident, skey)
								if obj_opt != none {
									obj_type := obj_opt as types.Type
									mut typ := obj_type as types.Struct
									typ.remove_method(node.ident)
									scope.update(struct_ident, types.Type(typ)) or { panic(err) }
								} else {
									panic('(${@FILE_LINE}) no type found for struct "${struct_ident}"... this should not happen')
								}
							}
						}
					}
				}
				else {
					panic('(${@FILE_LINE}) unsupported expression type ${node.type_name()} for marking')
				}
			}
		}
		else {
			panic('(${@FILE_LINE}) unsupported node type ${node.type_name()} for marking')
		}
	}
}

// fn (mut f Facts) gather_types(node ast.Node) {
// 	// TODO: currently unused
// 	mut scope := f.scope(f.key)
// 	// dump(node)
// 	match node {
// 		ast.Program {
// 			for stmt in node.body {
// 				f.gather_types(stmt)
// 			}
// 		}
// 		ast.Expr {
// 			if node is ast.FnExpr {
// 				// eprintln('heyo')
// 				// dump(node)
// 				if receiver := node.receiver {
// 					if obj := scope.find(receiver.ident) {
// 						if obj is types.Type {
// 							mut st := obj as types.Struct
// 							st.methods << types.Method{
// 								ident: node.ident
// 								type:  types.FnType{
// 									// return_type: types.from_ast_type(node.return_type)
// 								}
// 							}
// 							eprintln('hep')
// 							scope.objects[receiver.ident] = types.Type(st)
// 						}
// 					}
// 				}
// 				if body := node.body {
// 					// dump('${body.type_name()}')
// 					block := body as ast.BlockStmt
// 					for stmt in block.body {
// 						f.gather_types(ast.Node(stmt))
// 					}
// 				}
// 			}
// 		}
// 		ast.Stmt {
// 			if node is ast.StructDeclStmt {
// 				if obj := scope.find(node.ident) {
// 					if obj is types.Type {
// 						// dump(node.scope_id())
// 						// dump(node)
// 						// dump(obj)
// 						// mut st := obj as types.Struct
// 						// TODO: some kind of merge here??
// 						// st.methods << types.Method{
// 						// 	ident: node.ident
// 						// 	type:  types.FnType{
// 						// 		// return_type: types.from_ast_type(node.return_type)
// 						// 	}
// 						// }
// 						// scope.objects[node.ident] = types.Type(st)
// 					}
// 				} else {
// 					dump(node.scope_id())
// 					st := types.Type(node.type())
// 					scope.insert(node.ident, st) or { panic(err) }
// 				}
// 			}
// 			//    else if node is ast.DeclStmt {
// 			// ident := node.ident
// 			// if node.value is ast.FnExpr {
// 			// 	fn_expr := node.value
// 			//
// 			// 	if receiver := fn_expr.receiver {
// 			// 		f.key.add(receiver.ident)
// 			// 		f.key.add(ident)
// 			// 		f.gather_types(ast.Node(ast.Expr(fn_expr)))
// 			// 		f.key.pop()
// 			// 		f.key.pop()
// 			// 	} else {
// 			// 		f.key.add(ident)
// 			// 		f.gather_types(ast.Node(ast.Expr(fn_expr)))
// 			// 		f.key.pop()
// 			// 	}
// 			// 	// dump(fn_expr)
// 			// }
// 			// else if node.value is ast.StructInitExpr {
// 			// 		// dump(node.value)
// 			// 		struct_type_ident := (node.value.type as UserType).ident
// 			// 		typ, _ := f.find_object(, f.key)
// 			// 		// TODO: convert node.value.type to the type `Struct`
// 			// 		if typ != none {
// 			// 			var := types.Var{
// 			// 				// pos: node.pos
// 			// 				ident: ident
// 			// 				type:  typ.type()
// 			// 			}
// 			// 			dump(var)
// 			// 			scope.insert(node.ident, var) or { panic(err) }
// 			// 		} else {
// 			// 			panic('(${@FILE_LINE}) can not locate type of "${ident}" from ${f.key}')
// 			// 		}
// 			// 	}
// 			// }
// 		}
// 	}
// }
