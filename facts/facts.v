module facts

import w.ast
import w.types
import w.bytecode as bc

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
	stats        Stats
	scopes       map[string]&Scope
	modules      map[string]ast.AST
	struct_decls map[string]ast.StructDeclStmt
	fn_cache     map[string]bc.Fn // [<global.module>] -> Fn
	// TODO: used by VM compiler instances... should they live here?
	vm_struct_method_index map[string]int
}

pub struct Stats {
pub mut:
	comptime_expr u16
	used_calls    map[string]map[string]CallUsage // TODO: rename to call_graph ??
}

pub fn (s &Stats) get_call_usage(calling_scope_id string, ident_scope_id string) CallUsage {
	return s.used_calls[calling_scope_id][ident_scope_id] or { CallUsage{} }
}

pub fn (mut s Stats) set_call_usage(calling_scope_id string, ident_scope_id string, call_usage CallUsage) {
	s.used_calls[calling_scope_id][ident_scope_id] = call_usage
}

pub fn (mut s Stats) set_call_recursive(calling_scope_id string, ident_scope_id string, is_recursive bool) {
	mut cu := s.get_call_usage(calling_scope_id, ident_scope_id)
	cu.is_recursive = is_recursive
	s.set_call_usage(calling_scope_id, ident_scope_id, cu)
}

pub fn (mut s Stats) update_call_usage(calling_scope_id string, ident_scope_id string, call_usage CallUsage) {
	mut cu := s.used_calls[calling_scope_id][ident_scope_id] or { CallUsage{} }
	cu.references += call_usage.references
	cu.ct_calls += call_usage.ct_calls
	cu.rt_calls += call_usage.rt_calls
	s.used_calls[calling_scope_id][ident_scope_id] = cu
}

pub fn (s &Stats) calls() map[string]CallUsage {
	mut call_s := map[string]CallUsage{}
	for _, used_scopes in s.used_calls {
		for k, used_call in used_scopes {
			call_s[k].references += used_call.references
			call_s[k].rt_calls += used_call.rt_calls
			call_s[k].ct_calls += used_call.ct_calls
		}
	}
	return call_s
}

@[params]
pub struct CallUsage {
pub mut:
	is_recursive bool
	references   int
	rt_calls     int
	ct_calls     int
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

pub fn (k ScopeKey) id() string {
	return k.s.join('.')
}

pub fn Facts.new() &Facts {
	return &Facts{}
}

pub fn (mut f Facts) scope(key ScopeKey) &Scope {
	k := key.id()
	return f.scopes[k] or {
		s := Scope.new(k)
		f.scopes[k] = s
		s
	}
}

pub fn (mut f Facts) find_scope(key ScopeKey) ?&Scope {
	k := key.id()
	return f.scopes[k] or { none }
}

pub fn (f &Facts) find_object(ident string, key ScopeKey) (?types.Object, &Scope) {
	// eprintln('> facts scope ${key} locating ${ident}...')
	mut k := key
	mut scope := f.scopes[k.id()] or {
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

pub fn (f &Facts) find_var(ident string, key ScopeKey) (?types.Var, &Scope) {
	obj_opt, scope := f.find_object(ident, key)

	if obj_opt != none {
		if obj_opt is types.Var {
			return obj_opt, scope
		}
	}
	return none, unsafe { nil }
}

pub fn (f &Facts) find_type(ident string, key ScopeKey) (?types.Type, &Scope) {
	obj_opt, scope := f.find_object(ident, key)

	if obj_opt != none {
		if obj_opt is types.Type {
			return obj_opt, scope
		}
	}
	return none, unsafe { nil }
}

pub fn (f &Facts) find_type_or_error(ident string, key ScopeKey) !(types.Type, &Scope) {
	obj_type, scope := f.find_type(ident, key)
	if obj_type == none {
		return error('(${@FILE_LINE}) could not find identifier "${ident}" from scope id "${key}"')
	} else {
		return obj_type, scope
	}
}

pub fn (mut f Facts) module_key(mod string) {
	f.key.s.delete(1)
	f.key.s.insert(1, mod)
}

pub fn (mut f Facts) default_key() {
	f.key = c_default_key
}

pub fn (mut f Facts) reset_key() {
	assert f.key.s.len >= 2
	if f.key.s.len > 2 {
		f.key.s.trim(2)
	}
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
					match mark {
						.used {}
						.unused {
							if node.is_method {
								$if trace_facts ? {
									call_type := node.call_type()
									eprintln('> facts(mark:${mark}) ${call_type} "${scope_id}"')
								}
								// NOTE: if the unused function is a struct method we update it's type here
								mut skey := ScopeKey.from_id(scope_id)
								skey.pop() // method ident
								struct_ident := skey.pop()

								type_type, mut scope := f.find_type_or_error(struct_ident,
									skey) or {
									panic('(${@FILE_LINE}) no type found for struct "${struct_ident}"... this should not happen')
								}
								mut typ := type_type as types.Struct
								typ.remove_method(node.ident)
								scope.update(struct_ident, types.Type(typ)) or { panic(err) }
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

pub fn (mut f Facts) scope_id() string {
	scope_id := f.key.id()
	_ := f.scopes[scope_id] or {
		s := Scope.new(scope_id)
		f.scopes[scope_id] = s
		s
	}
	return scope_id
}

pub fn (mut f Facts) scope_enter(node ast.Node) {
	match node {
		ast.AST {}
		ast.Stmt {}
		ast.Expr {
			match node {
				ast.FnExpr {
					if receiver := node.receiver() {
						f.key.add(receiver.type.ident())
					}
					f.key.add(node.ident)
				}
				else {}
			}
		}
	}
}

pub fn (mut f Facts) scope_leave(node ast.Node) {
	match node {
		ast.AST {}
		ast.Stmt {}
		ast.Expr {
			match node {
				ast.FnExpr {
					if node.is_method {
						f.key.pop()
					}
					f.key.pop()
				}
				else {}
			}
		}
	}
}

// TODO: this should maybe return a more "juicy" struct with various info so the caller can choose in more
// detail what/how to show the various info coming from the type system. E.g. the struct name
// if MemberExpr left side is a struct etc...
pub fn (f &Facts) call_expr_fn_name(expr ast.CallExpr) string {
	callee := expr.callee
	return match callee {
		ast.IdentExpr {
			callee.value
		}
		ast.MemberExpr {
			callee.ident
		}
		else {
			'<unknown>'
		}
	}
}
