// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
module cat

import w
import w.ast
import w.bytecode as bc
import w.dag
import w.token
import w.facts as _ { Facts, ScopeKey, Usage }
import w.types

$if time_cat ? || time_all ? {
	import time
}

@[flag]
pub enum FinalizeStage {
	prepare
	comptime_checker
	comptime
	resolve_types
	rewrite
	checker
	post_comptime
	sanity_checks
}

@[params]
pub struct FinalizeConfig {
	stages FinalizeStage = ~FinalizeStage.zero()
}

@[params]
pub struct CatConfig {
pub:
	wtrace w.Trace
	facts  &Facts
}

pub struct DeclStmtSortInfo {
pub mut:
	decl_stmt ast.DeclStmt
	fn_expr   ast.FnExpr
	ident     string
	usage     Usage
}

struct ComptimeState {
	facts &Facts
	calls u16
}

// ComptimeEval holds data for dynamic evaluation one block of W code.
pub struct ComptimeEval {
pub mut:
	body []ast.StmtId
}

pub struct Cat {
mut:
	facts          &Facts
	wtrace         w.Trace
	comptime_calls u16
	comptime_stack []ComptimeState
	module_solver  dag.Solver // accumulates imports for cycle detection. Not saved/restored in ComptimeState intentionally.
	pre_parsed     map[string]PreParsedFile
	checker        Checker
	eval           ComptimeEval
}

fn (mut c Cat) push_comptime_state() {
	c.comptime_stack << ComptimeState{
		facts: c.facts
		calls: c.comptime_calls
	}
}

fn (mut c Cat) pop_comptime_state() {
	state := c.comptime_stack.pop()
	c.facts = state.facts
	c.comptime_calls = state.calls
}

pub fn make(config CatConfig) Cat {
	return Cat{
		facts:  config.facts
		wtrace: config.wtrace
	}
}

// finalize finalizes `code_ast` by checking various AST constructs and making various transformations
// to the AST e.g. transformations of `ast.CompTime*` nodes to `ast.*LitExpr`.
// finalize expects `code_ast` to be a full AST.
// NOTE: it is strongly adviced that programmers handle any `code_ast.errors` after calling this method
pub fn (mut c Cat) finalize(mut code_ast ast.AST, config FinalizeConfig) ! {
	assert c.facts != unsafe { nil }
	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} stages ${config.stages}')
	}
	c.wtrace = c.wtrace.bump_level()
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	if config.stages.has(.prepare) {
		c.prepare(mut code_ast, config)!
		if code_ast.errors.len > 0 {
			return
		}
	}

	if config.stages.has(.comptime_checker) {
		c.comptime_checker(mut code_ast)!
		if code_ast.errors.len > 0 {
			return
		}
	}

	if config.stages.has(.comptime) {
		c.comptime(mut code_ast)!
		if code_ast.errors.len > 0 {
			return
		}
	}

	if config.stages.has(.resolve_types) {
		c.resolve_types(mut code_ast)!
		if code_ast.errors.len > 0 {
			return
		}
	}

	if config.stages.has(.rewrite) {
		c.rewrite(mut code_ast, config)
		if code_ast.errors.len > 0 {
			return
		}
	}

	if config.stages.has(.post_comptime) {
		c.post_comptime(mut code_ast, config)
		if code_ast.errors.len > 0 {
			return
		}
	}

	if config.stages.has(.checker) {
		c.checker = Checker{} // reset the checker state from the comptime run
		c.checker(mut code_ast)!
		if code_ast.errors.len > 0 {
			return
		}
	}
	// $if dump_final ? {
	// 	eprintln('> cat final ${code_ast.type} AST:')
	// 	code_ast.dump()
	// }

	if config.stages.has(.sanity_checks) {
		c.sanity_checks(code_ast)!
	}
	c.wtrace = c.wtrace.unbump_level()
	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} done stages ${config.stages}')
	}
}

fn (mut c Cat) sort_top_level_orders(mut code_ast ast.AST) ! {
	if c.facts.code.has_fn_main {
		_ := c.facts.scopes[code_ast.scope_id] or {
			panic('(${@FILE_LINE}) failed looking up scope "${code_ast.scope_id}"')
		}
		// dump(ast_scopes)
	} else {
		if code_ast.type == .module {
			_ := c.facts.scopes[code_ast.scope_id] or {
				panic('(${@FILE_LINE}) failed looking up scope "${code_ast.scope_id}"')
			}
		}
	}

	mut top_level_ordered := c.facts.solver.resolve() or { panic(err) }
	$if dump_top_level_order ? {
		eprintln('> facts cat ${@FN} order of resolved dependencies:')
		// dump(c.facts.solver)
		for fqi in top_level_ordered {
			eprintln('> * ${fqi}')
		}
	}
	if c.facts.code.has_fn_main {
		mut delete_indicies := []int{cap: code_ast.body.len}
		mut new_top_level := []ast.StmtId{cap: code_ast.body.len}
		mut main_decl_stmt_id := ast.StmtId(ast.c_nothing)
		for i, fqi in top_level_ordered {
			fqi_scope_key := ScopeKey.from_id(fqi)
			module_id := fqi_scope_key.module_id()
			mut type := fqi.all_before_last('.').all_after_last('.')
			if !type.is_title() {
				type = ''
			}
			ident := fqi.all_after_last('.')
			// eprintln('cur i: ${i} fqi: ${fqi}')
			// tl_stmt := code_ast.tl_remove(fqi) or { panic(err) }
			for j, stmt_id in code_ast.body {
				tl_stmt := code_ast.stmt(stmt_id)
				// dump(tl_stmt)
				if tl_stmt is ast.DeclStmt {
					if tl_stmt.scope_id == module_id && tl_stmt.ident == ident {
						if ident == w.c_main_fn_ident {
							code_ast.body.delete(j)
							delete_indicies << i
							main_decl_stmt_id = stmt_id
							break
						}
						value := code_ast.expr(tl_stmt.value)
						if value is ast.FnExpr {
							fn_expr := value
							if fn_expr.is_method {
								receiver_type := fn_expr.params[0].type
								st_ident := if receiver_type is types.Struct {
									receiver_type.ident
								} else if receiver_type is types.Enum {
									receiver_type.ident
								} else {
									receiver_type.ident()
								}
								if st_ident == type {
									// dump('found FQI (method) ${fqi}')
								}
							} else {
								if type == '' {
									// dump('found FQI (fn) ${fqi}')
								} else {
									// TODO: fix this in when calling facts.solver.add_once ... somewhere
									// dump('found FQI (field?) ${fqi}')
									continue
								}
							}
						} else if value is ast.IdentExpr {
							// dump('found FQI (ident) ${fqi}')
						} else if value.is_literal() {
							// dump('found FQI (literal) ${fqi}')
						}
						code_ast.body.delete(j)
						delete_indicies << i
						new_top_level << stmt_id
						break
					}
				} else if tl_stmt is ast.UnionOrStructDeclStmt {
					if tl_stmt.scope_id == module_id && tl_stmt.ident == ident {
						// dump('found FQI (struct) ${fqi}')
						code_ast.body.delete(j)
						delete_indicies << i
						new_top_level << stmt_id
						break
					}
				} else if tl_stmt is ast.EnumDeclStmt {
					if tl_stmt.scope_id == module_id && tl_stmt.ident == ident {
						// dump('found FQI (enum) ${fqi}')
						code_ast.body.delete(j)
						delete_indicies << i
						new_top_level << stmt_id
						break
					}
				} else if tl_stmt is ast.AliasDeclStmt {
					// if tl_stmt.scope_id == module_id && tl_stmt.ident == ident {
					// 	code_ast.body.delete(j)
					// 	delete_indicies << i
					// 	new_top_level << stmt_id
					// 	break
					// }
				}
			}
		}

		// for i, fqi in top_level_ordered {
		// 	if i !in delete_indicies {
		// 		dump('Ordering did not handle: ${fqi}')
		// 	}
		// }

		new_top_level << code_ast.body
		if code_ast.type == .program {
			new_top_level << main_decl_stmt_id
		}
		code_ast.body = new_top_level
		// dump(top_level_ordered)
		// dump(code_ast)
	}
}

// include_builtin implicitly includes the `builtin` module needed for W's builtin types and data structures.
pub fn (mut c Cat) include_builtin() ! {
	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN}')
		defer(fn) { eprintln('${c.wtrace.indent('<')} cat ${@FN}') }
	}
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}
	// implicitly `$import builtin` - uses a temporary AST for node allocation
	mut tmp_ast := ast.AST{}
	tmp_ast.init_pools()
	source_id := tmp_ast.make_expr(ast.IdentExpr{
		value: w.c_builtin_ident
	})
	import_stmt_id := tmp_ast.make_stmt(ast.ImportStmt{
		source: source_id
		alias:  w.c_builtin_ident
	})
	c.comptime_import(mut tmp_ast, ast.CompTimeStmt{
		ident: .import
		stmt:  import_stmt_id
	})!
}

// prepare prepares the CAT with data needed in later stages
fn (mut c Cat) prepare(mut code_ast ast.AST, config FinalizeConfig) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	// if code_ast.type == .module && code_ast.modules.len > 0 {
	// 	code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not have sub-modules (YET?), only "${w.c_main_fn_scope}" can')
	// }

	mut pos_main := w.Pos{}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if value is ast.FnExpr {
					fn_expr := value
					if code_ast.type != .program && fn_expr.ident == w.c_main_fn_ident {
						code_ast.error('(${@FILE_LINE}) ${code_ast.type} "${code_ast.scope_id}" can not define a main function, only "${w.c_main_fn_scope}" can',
							pos: fn_expr.pos
						)
					}
					if fn_expr.scope_id() == w.c_main_fn_scope_id {
						node := fn_expr
						ident := node.ident
						if c.facts.code.has_fn_main {
							code_ast.error('(${@FILE_LINE}) function "${ident}" can only be declared once in a program',
								pos: pos_main
							)
						}
						if node.captures.len > 0 {
							code_ast.error('(${@FILE_LINE}) function "${ident}" can not be a closure and may thus not capture variables',
								pos: node.pos
							)
						}
						if node.params.len > 0 {
							code_ast.error('(${@FILE_LINE}) function "${ident}" can not take parameters',
								pos: node.pos
							)
						}
						pos_main = node.pos
						c.facts.code.has_fn_main = true
					}
				}
			}
			else {}
		}
	}
	if code_ast.errors.len > 0 {
		return
	}

	$if trace_facts ? {
		if c.facts.code.has_fn_main {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) has main function')
		} else {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) has NO main function')
		}
		if c.facts.code.has_context {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) uses context')
		} else {
			eprintln('> facts AST "${code_ast.scope_id}" (${code_ast.type}) does NOT use context')
		}
	}
}

fn (mut c Cat) resolve_types(mut code_ast ast.AST) ! {
	c.register_missing_types(code_ast, code_ast.body)! // TODO: currently (20260404) only a small number of tests fail, if this is commented...
	c.fill_union_or_struct_init_defaults(mut code_ast)
}

// register_missing_types walks the AST after compile time constructs like `$if`, `$import` and `$load`, to register missing types.
fn (mut c Cat) register_missing_types(code_ast ast.AST, body []ast.StmtId) ! {
	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				match value {
					ast.CallExpr {
						callee := code_ast.expr(value.callee)
						if callee is ast.IdentExpr {
							c.register_missing_call_decl(stmt.scope_id, stmt.ident, callee.value)!
						} else if callee is ast.MemberExpr {
							left_expr := code_ast.expr(callee.left)
							if left_expr is ast.IdentExpr {
								c.register_missing_module_call_decl(stmt.scope_id, stmt.ident,
									left_expr.value, callee.ident)!
							}
						}
					}
					ast.UnionOrStructInitExpr {
						c.register_missing_struct_init_decl(stmt.scope_id, stmt.ident,
							value.type_ident)!
					}
					ast.MemberExpr {
						left_expr := code_ast.expr(value.left)
						if left_expr is ast.IdentExpr {
							c.register_missing_member_decl(stmt.scope_id, stmt.ident,
								left_expr.value)!
						}
					}
					ast.CompTimeExpr {
						// NOTE: some illegal constructs like `var := $run fn()` leaves unresolved CompTimeExpr(s)
						// We "forward" those to the checker which should catch anything invalid falling through.
						// return error('(${@FILE_LINE}) error call CompTimeExpr should be resolved by now. Unresolved:\n${value}')
					}
					ast.FnExpr {
						block := code_ast.stmt(value.body) as ast.BlockStmt
						c.register_missing_types(code_ast, block.body)!
					}
					else {}
				}
			}
			ast.UnionOrStructDeclStmt {
				c.register_missing_decl_type(stmt.scope_id, stmt.ident, stmt.type())!
			}
			ast.EnumDeclStmt {
				mut fields := []types.EnumField{}
				mut running := i64(0)
				for f in stmt.fields {
					if f.value != ast.c_nothing {
						v := code_ast.expr(f.value)
						if v is ast.BasicLitExpr && v.kind == .integer {
							running = v.value.i64()
						}
					}
					fields << types.EnumField{
						ident: f.ident
						value: running
					}
					running++
				}
				enum_type := types.Type(types.Enum{
					ident:   stmt.ident
					as_type: stmt.as_type
					fields:  fields
				})
				c.register_missing_decl_type(stmt.scope_id, stmt.ident, enum_type)!
			}
			ast.AliasDeclStmt {
				c.register_missing_decl_type(stmt.scope_id, stmt.ident, stmt.type())!
			}
			ast.CompTimeStmt {
				// NOTE: some illegal constructs may leave CompTimeStmt(s) unresolved.
				// We "forward" those to the checker which should catch anything rewrite_enum_value_exprsid falling through.
				// return error('(${@FILE_LINE}) error call CompTimeStmt should be resolved by now')
			}
			else {}
		}
	}
}

// register_missing_struct_init_decl registers `var_ident` as a `types.Var` of `type_ident`.
fn (mut c Cat) register_missing_struct_init_decl(scope_id string, var_ident string, type_ident string) ! {
	mut scope := c.facts.scopes[scope_id] or { return }
	if scope.find(var_ident) != none {
		return
	}
	sk := ScopeKey.from_id(scope_id)
	type_opt, scope_def := c.facts.find_type(type_ident, sk)
	if type_type := type_opt {
		if type_type is types.Struct || type_type is types.Union {
			scope.insert(var_ident, types.Var{
				ident: var_ident
				type:  types.TRef{
					scope_id: scope_def.name
					ident:    type_ident
				}
			}) or {
				return error('(${@FILE_LINE}) error inserting "${var_ident}" (UnionOrStructInitExpr) to scope "${scope.name}": ${err.msg()}')
			}
		}
	}
}

// register_missing_member_decl registers `var_ident` as a `types.Var` of `type_ident`.
fn (mut c Cat) register_missing_member_decl(scope_id string, var_ident string, type_ident string) ! {
	mut scope := c.facts.scopes[scope_id] or { return }
	if scope.find(var_ident) != none {
		return
	}
	sk := ScopeKey.from_id(scope_id)
	type_opt, type_scope := c.facts.find_type(type_ident, sk)
	if type_type := type_opt {
		if type_type is types.Enum {
			scope.insert(var_ident, types.Var{
				ident: var_ident
				type:  types.TRef{
					scope_id: type_scope.name
					ident:    type_type.ident
				}
			}) or {
				return error('(${@FILE_LINE}) error inserting "${var_ident}" (MemberExpr enum) to scope "${scope.name}": ${err.msg()}')
			}
		}
	}
}

// register_missing_decl_type registers `ident` as `type` in the scope at `scope_id`.
fn (mut c Cat) register_missing_decl_type(scope_id string, ident string, type types.Type) ! {
	mut scope := c.facts.scopes[scope_id] or { return }
	if scope.find(ident) != none {
		return
	}
	scope.insert(ident, type) or {
		return error('(${@FILE_LINE}) error inserting type "${ident}" to scope "${scope.name}": ${err.msg()}')
	}
}

fn (mut c Cat) register_missing_call_decl(scope_id string, var_ident string, callee_ident string) ! {
	mut scope := c.facts.scopes[scope_id] or { return }
	if scope.find(var_ident) != none {
		return
	}
	sk := ScopeKey.from_id(scope_id)
	type_opt, _ := c.facts.find_type(callee_ident, sk, var_refs: false)
	if type_type := type_opt {
		match type_type {
			types.FnType {
				if fn_rt := type_type.return_type {
					scope.insert(var_ident, types.Var{
						ident: var_ident
						type:  fn_rt
					}) or {
						return error('(${@FILE_LINE}) error inserting "${var_ident}" to scope "${scope.name}": ${err.msg()}')
					}
				}
			}
			else {}
		}
	}
}

fn (mut c Cat) register_missing_module_call_decl(scope_id string, var_ident string, module_ident string, fn_ident string) ! {
	mut scope := c.facts.scopes[scope_id] or { return }
	if scope.find(var_ident) != none {
		return
	}
	module_ := c.facts.modules[module_ident] or { return }
	sk := ScopeKey.from_id(module_.scope_id)
	type_opt, _ := c.facts.find_type(fn_ident, sk, var_refs: false)
	if type_type := type_opt {
		match type_type {
			types.FnType {
				if fn_rt := type_type.return_type {
					scope.insert(var_ident, types.Var{
						ident: var_ident
						type:  fn_rt
					}) or {
						return error('(${@FILE_LINE}) error inserting "${var_ident}" to scope "${scope.name}": ${err.msg()}')
					}
				}
			}
			else {}
		}
	}
}

pub fn (mut c Cat) post_comptime(mut code_ast ast.AST, config FinalizeConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	// TODO: does not do what it should yet... The idea is to remove unused functions that where only used at compile time
	mut facts := c.facts

	usages := facts.stats.usages.clone()
	calls := facts.calls()

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *BEFORE* (${code_ast.type} "${code_ast.scope_id}") ===')

		if usages.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls {
			assert usage.ct_calls == 0
			if usage.references == 1 && usage.rt_calls == 0 && usage.ct_calls == 0 {
				eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
					usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime) **TODO: UNUSED, COULD BE REMOVED FROM AST**')
			} else {
				eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
					usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
			}
		}
	}

	// TODO: assert that the stats *BEFORE* a clean run is the same as *AFTER* this will ensure data integrity.
	facts.stats.usages.clear()
	c.usage_collect(mut code_ast)

	usages_after := facts.stats.usages.clone()
	calls_after := facts.calls()

	// assert usages_after == usages
	// assert calls_after == calls

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *AFTER* (${code_ast.type} "${code_ast.scope_id}") ===')
		if usages_after.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls_after {
			assert usage.ct_calls == 0
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
	}

	// dump(facts.scopes)
	// for fn_decl in fn_decls {
	// 	include_function := fn_decl.usage.rt_calls > 0 || fn_decl.usage.references > 0
	// 		|| fn_decl.ident == w.c_main_fn_scope_id
	// 	if !include_function {
	// 		facts.mark(ast.Expr(fn_decl.fn_expr), .unused)
	// 	} else {
	// 		new_program_body << fn_decl.decl_stmt
	// 		facts.mark(ast.Expr(fn_decl.fn_expr), .used)
	// 	}
	// }
}

fn (mut c Cat) track_builtin_member_use(resolved types.Type, key ScopeKey, callee_ident string, hit_scope_id string, usage Usage) bool {
	if resolved is types.Primitive {
		if resolved.type !in w.c_typed_primitives {
			return false
		}
		c.facts.update_usage(hit_scope_id, '${w.c_global_ident}.${resolved.ident()}.${callee_ident}',
			usage)
		return true
	}
	builtin_ident := match resolved {
		types.Array { w.c_builtin_array_ident }
		types.String { w.c_builtin_string_ident }
		types.Rune { w.c_builtin_rune_ident }
		else { return false }
	}
	type_opt, type_scope := c.facts.find_type(builtin_ident, key)
	if type_opt != none {
		c.facts.update_usage(hit_scope_id, '${type_scope.name}.${builtin_ident}.${callee_ident}',
			usage)
	}
	return true
}

// TODO: find a much nicer solution for this.
// usage_collect iterates directly over the AST exprs pool to collect usage
// statistics instead of using the tree-based visit_node walker.
fn (mut c Cat) usage_collect(mut code_ast ast.AST) {
	mut facts := c.facts

	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.CompTimeExpr {
			if expr.ident == .run {
				call_expr := (code_ast.expr(expr.expr) as ast.CallExpr)
				callee := code_ast.expr(call_expr.callee)
				key := ScopeKey.from_id(call_expr.scope_id)
				match callee {
					ast.IdentExpr {
						ident := callee.value
						type_opt, scope := facts.find_type(ident, key)
						if type_opt != none {
							assert type_opt is types.FnType
							ident_scope_id := '${scope.name}.${ident}'
							facts.update_usage(call_expr.scope_id, ident_scope_id,
								ct_calls: 1
								// NOTE: this is hack because of how the AST is traversed.
								// Currently we can only do comptime on ASTs that can actually run. So programs
								// that have a main function have to have their definition orders resolved/sorted
								// since W allows e.g. method definitions before definition of the receiver
								// (but only in programs with a main?). Usage collection is currently used for this ordering,
								// so for some reason the function is also counted as a runtime call when the tree is traversed.
								rt_calls: -1
							)
						}
					}
					ast.MemberExpr {
						callee_left := code_ast.expr(callee.left)
						if callee_left is ast.IdentExpr {
							ident_left := callee_left.value
							if module_ := facts.modules[ident_left] {
								module_id := module_.scope_id
								module_scope_key := ScopeKey.from_id(module_id)
								type_opt, _ := facts.find_type(callee.ident, module_scope_key)
								if type_opt != none {
									assert type_opt is types.FnType
									ident_scope_id := '${module_id}.${callee.ident}'
									facts.update_usage(call_expr.scope_id, ident_scope_id,
										ct_calls: 1
										rt_calls: -1
									)
								}
							}
						}
					}
					else {
						panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
					}
				}
			}
		} else if expr is ast.CallExpr {
			call_expr := expr
			callee := code_ast.expr(call_expr.callee)
			key := ScopeKey.from_id(call_expr.scope_id)
			match callee {
				ast.IdentExpr {
					ident := callee.value
					type_opt, scope := facts.find_type(ident, key)
					if type_opt != none {
						// type_opt may be a Primitive when the callee is a type-cast
						// expression like `f32(x)` - skip those, only track fn calls.
						if type_opt is types.FnType {
							ident_scope_id := '${scope.name}.${ident}'
							facts.update_usage(call_expr.scope_id, ident_scope_id,
								rt_calls: 1
							)
						}
					}
				}
				ast.MemberExpr {
					// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
					callee_left := code_ast.expr(callee.left)
					match callee_left {
						ast.IdentExpr {
							ident_left := callee_left.value

							if module_ := facts.modules[ident_left] {
								module_id := module_.scope_id
								module_scope_key := ScopeKey.from_id(module_id)
								type_opt, _ := facts.find_type(callee.ident, module_scope_key)
								if type_opt != none {
									assert type_opt is types.FnType
									ident_scope_id := '${module_id}.${callee.ident}'
									facts.update_usage(call_expr.scope_id, ident_scope_id,
										rt_calls: 1
									)
								}
							} else {
								var_opt, _ := facts.find_var(ident_left, key)
								if var_opt != none {
									resolved := facts.resolve_type(var_opt.type, key, ptr: true)
									if resolved is types.Struct || resolved is types.Union
										|| resolved is types.Enum || resolved is types.Alias {
										type_opt, type_scope := facts.find_type(resolved.ident(),
											key, module_scopes: true)
										if type_opt != none {
											sident_scope_id := '${type_scope.name}.${resolved.ident()}.${callee.ident}'
											facts.update_usage(call_expr.scope_id, sident_scope_id,
												rt_calls: 1
											)
										}
									} else if c.track_builtin_member_use(resolved, key,
										callee.ident, call_expr.scope_id, rt_calls: 1)
									{
									} else {
										panic('(${@FILE_LINE}) unhandled type "${var_opt.type.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
									}
								}
							}
						}
						ast.ContextExpr {
							// context.method() - track usage so method is included in scripts
							type_opt, type_scope := facts.find_type(w.c_builtin_context_ident,
								key)
							if type_opt != none {
								sident_scope_id := '${type_scope.name}.${w.c_builtin_context_ident}.${callee.ident}'
								facts.update_usage(call_expr.scope_id, sident_scope_id,
									rt_calls: 1
								)
							}
						}
						ast.MemberExpr {
							// Nested member call (e.g., o.inner.method()) is visited separately in flat iteration, no extra tracking needed.
						}
						ast.BasicLitExpr {
							lit_type := c.infer_type(code_ast, callee_left) or {
								panic('(${@FILE_LINE}) could not infer type of `BasicLitExpr`')
							}.default_type()
							c.track_builtin_member_use(lit_type, key, callee.ident, call_expr.scope_id,
								rt_calls: 1
							)
						}
						ast.CallExpr {
							// Method called on return value `fn_ret_struct(...).method()`.
							// Resolve the inner call's return type and track method usage.
							inner_callee := code_ast.expr(callee_left.callee)
							if inner_callee is ast.IdentExpr {
								fn_type_opt, _ := facts.find_type(inner_callee.value,
									key)
								if fn_type := fn_type_opt {
									if fn_type is types.FnType {
										if ret_type := fn_type.return_type {
											resolved := facts.resolve_type(ret_type, key, ptr: true)
											if resolved is types.Struct || resolved is types.Union
												|| resolved is types.Enum {
												type_opt, type_scope := facts.find_type(resolved.ident(),
													key, module_scopes: true)
												if type_opt != none {
													sident_scope_id := '${type_scope.name}.${resolved.ident()}.${callee.ident}'
													facts.update_usage(call_expr.scope_id,
														sident_scope_id,
														rt_calls: 1
													)
												}
											}
										}
									}
								}
							}
						}
						else {
							panic('(${@FILE_LINE}) unexpected type "${callee_left.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
						}
					}
				}
				ast.FnExpr {
					ident := callee.ident
					type_opt, scope := facts.find_type(ident, key)
					if type_opt != none {
						assert type_opt is types.FnType
						ident_scope_id := '${scope.name}.${ident}'
						facts.update_usage(call_expr.scope_id, ident_scope_id,
							references: 1
						)
					}
				}
				ast.CallExpr {
					// NOTE: nested CallExpr callees are handled naturally by the flat iteration
				}
				ast.GroupExpr {
					// NOTE: GroupExpr as callee is not supported; caught by checker as an error
				}
				else {
					panic('(${@FILE_LINE}) unsupported CallExpr callee: ${callee.type_name()}')
				}
			}
		} else if expr is ast.MemberExpr {
			// TODO: methodize or functionize this remember there's several of these, maybe make it callback based?
			callee := expr
			key := ScopeKey.from_id(expr.scope_id)
			callee_left := code_ast.expr(callee.left)
			match callee_left {
				ast.IdentExpr {
					ident_left := callee_left.value

					if module_ := facts.modules[ident_left] {
						module_id := module_.scope_id
						module_scope_key := ScopeKey.from_id(module_id)
						type_opt, _ := facts.find_type(callee.ident, module_scope_key)
						if type_opt != none {
							if type_opt is types.FnType {
								ident_scope_id := '${module_id}.${callee.ident}'
								facts.update_usage(expr.scope_id, ident_scope_id,
									references: 1
								)
							} else {
								eprintln('TODO: (${@FILE_LINE}) unhandled type "${type_opt.type_name()}"')
							}
						}
					} else {
						var_opt, _ := facts.find_var(ident_left, key)
						if var_opt != none {
							resolved := facts.resolve_type(var_opt.type, key, ptr: true)
							if resolved is types.Struct || resolved is types.Union
								|| resolved is types.Enum || resolved is types.Alias {
								type_opt, type_scope := facts.find_type(resolved.ident(),
									key)
								if type_opt != none {
									sident_scope_id := '${type_scope.name}.${resolved.ident()}.${callee.ident}'
									facts.update_usage(expr.scope_id, sident_scope_id,
										references: 1
									)
								}
							} else if c.track_builtin_member_use(resolved, key, callee.ident,
								expr.scope_id, references: 1)
							{
							} else {
								panic('(${@FILE_LINE}) unhandled type "${var_opt.type.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
							}
						}
					}
				}
				ast.ContextExpr {
					// context.field - no usage tracking needed
				}
				ast.MemberExpr {
					// Nested member access (e.g., o.inner.value) is visited separately in flat iteration, no extra tracking needed.
				}
				ast.BasicLitExpr {
					lit_type := c.infer_type(code_ast, callee_left) or {
						panic('(${@FILE_LINE}) could not infer type of `BasicLitExpr`')
					}.default_type()
					c.track_builtin_member_use(lit_type, key, callee.ident, expr.scope_id,
						references: 1
					)
				}
				ast.CallExpr, ast.IndexExpr, ast.GroupExpr {
					// Sub-exprs are handled through flat iteration
				}
				else {
					panic('(${@FILE_LINE}) unexpected type "${callee_left.type_name()}" of left hand side of `MemberExpr` of member ${callee.ident}')
				}
			}
		} else if expr is ast.IdentExpr {
			ident := expr.value
			type_opt, scope := facts.find_type(ident, ScopeKey.from_id(expr.scope_id()))
			if type_opt != none {
				if type_opt is types.FnType {
					ident_scope_id := '${scope.name}.${ident}'
					facts.update_usage(expr.scope_id, ident_scope_id, references: 1)
				}
			}
		}
	}
}

// fill_union_or_struct_init_defaults iterates the AST and fill in struct/union default values
fn (mut c Cat) fill_union_or_struct_init_defaults(mut code_ast ast.AST) {
	mut facts := c.facts

	// TODO: the parser has defunct logic that sets `none` no matter what, that should probably be removed since we use
	// this step anyway...

	// update default_literal in types for all `UnionOrStructDeclStmt` (covers both struct and union)
	for i := 1; i < code_ast.stmts.len; i++ {
		stmt := code_ast.stmts[i]
		if stmt is ast.UnionOrStructDeclStmt {
			scope_id := stmt.scope_id()
			type_opt, _ := facts.find_type(stmt.ident, ScopeKey.from_id(stmt.scope_id))
			if type_type := type_opt {
				if type_type is types.Struct {
					mut st := type_type
					mut changed := false
					for fi, field in st.fields {
						if field.default_literal == none {
							if ast_field := stmt.get_field(field.ident) {
								if ast_field.default != ast.ExprId(ast.c_nothing) {
									d := code_ast.expr(ast_field.default)
									if lit := ast.expr_literal_string(d) {
										unsafe {
											st.fields[fi].default_literal = lit
										}
										changed = true
									} else if d is ast.IdentExpr {
										// const ref: resolve from AST body
										for body_stmt_id in code_ast.body {
											body_stmt := code_ast.stmt(body_stmt_id)
											if body_stmt is ast.DeclStmt {
												if body_stmt.ident == d.value {
													if body_lit := ast.expr_literal_string(code_ast.expr(body_stmt.value)) {
														unsafe {
															st.fields[fi].default_literal = body_lit
														}
														changed = true
													}
													break
												}
											}
										}
									}
								}
							}
						}
					}
					if changed {
						mut scope := facts.scope(ScopeKey.from_id(scope_id))
						scope.update(stmt.ident, types.Type(st)) or {}
					}
				} else if type_type is types.Union {
					mut ut := type_type
					mut changed := false
					for fi, field in ut.fields {
						if field.default_literal == none {
							if ast_field := stmt.get_field(field.ident) {
								if ast_field.default != ast.ExprId(ast.c_nothing) {
									d := code_ast.expr(ast_field.default)
									if lit := ast.expr_literal_string(d) {
										unsafe {
											ut.fields[fi].default_literal = lit
										}
										changed = true
									} else if d is ast.IdentExpr {
										for body_stmt_id in code_ast.body {
											body_stmt := code_ast.stmt(body_stmt_id)
											if body_stmt is ast.DeclStmt {
												if body_stmt.ident == d.value {
													if body_lit := ast.expr_literal_string(code_ast.expr(body_stmt.value)) {
														unsafe {
															ut.fields[fi].default_literal = body_lit
														}
														changed = true
													}
													break
												}
											}
										}
									}
								}
							}
						}
					}
					if changed {
						mut scope := facts.scope(ScopeKey.from_id(scope_id))
						scope.update(stmt.ident, types.Type(ut)) or {}
					}
				}
			}
		}
	}

	// fill missing fields with defaults on `UnionOrStructInitExpr`
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr {
			type_opt, scope := facts.find_type(expr.type_ident, ScopeKey.from_id(code_ast.scope_id))
			if type_type := type_opt {
				if type_type is types.Struct {
					fqi := '${scope.name}.${expr.type_ident}'
					mut sie := expr
					for field in type_type.fields {
						if !sie.has_field(code_ast, field.ident) {
							sie.add_field(mut code_ast, field.ident, fqi, ast.field_default_expr(mut code_ast,
								field))
						}
					}
					code_ast.set_expr(ast.ExprId(u32(i)), sie)
				} else if type_type is types.Union {
					// For unions, only fill with first field's default if no fields provided
					mut sie := expr
					if sie.fields.len == 0 && type_type.fields.len > 0 {
						fqi := '${scope.name}.${expr.type_ident}'
						field := type_type.fields[0]
						sie.add_field(mut code_ast, field.ident, fqi, ast.field_default_expr(mut code_ast,
							field))
					}
					code_ast.set_expr(ast.ExprId(u32(i)), sie)
				}
			}
		}
	}
}

// rewrite_enum_value_exprs rewrites EnumValueExpr to MemberExpr by scanning all enum types for a matching field.
// TODO: use type inference from surrounding context once type checker exists
fn (mut c Cat) rewrite_enum_value_exprs(mut code_ast ast.AST) {
	facts := c.facts
	// OPTIMIZE: count *all* node types to `stats` so we can avoid looping through all if e.g. no EnumValueExpr exists?
	// It can be done for other loops as well...
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.EnumValueExpr {
			mut found_enum_ident := ''
			mut found_count := 0
			for _, scope in facts.scopes {
				for _, obj in scope.objects {
					if obj is types.Type {
						if obj is types.Enum {
							if obj.has_field(expr.ident) {
								found_enum_ident = obj.ident
								found_count++
							}
						}
					}
				}
			}
			if found_count == 1 {
				// Create IdentExpr for the enum type name and rewrite to MemberExpr
				enum_ident_id := code_ast.make_expr(ast.IdentExpr{
					pos:      expr.pos
					value:    found_enum_ident
					scope_id: expr.scope_id
				})
				code_ast.set_expr(ast.ExprId(u32(i)), ast.MemberExpr{
					pos:      expr.pos
					left:     enum_ident_id
					ident:    expr.ident
					scope_id: expr.scope_id
				})
			} else {
				if found_count > 1 {
					code_ast.error('ambiguous enum field ".${expr.ident}": found in ${found_count} enum types; use explicit form',
						pos: expr.pos
					)
				} else {
					code_ast.error('no enum type with field ".${expr.ident}" found in scope',
						pos: expr.pos
					)
				}
			}
		}
	}
}

// rewrite_alias_calls rewrites `MyAlias(x)` `CallExpr` into a `CastExpr` if the callee resolves to a `types.Alias`.
fn (mut c Cat) rewrite_alias_calls(mut code_ast ast.AST) {
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.CallExpr {
			continue
		}
		call := expr as ast.CallExpr
		callee := code_ast.expr(call.callee)
		if callee !is ast.IdentExpr {
			continue
		}
		ident := (callee as ast.IdentExpr)
		type_opt, _ := c.facts.find_type(ident.value, ScopeKey.from_id(ident.scope_id))
		if t := type_opt {
			if t is types.Alias {
				if call.args.len != 1 {
					code_ast.errors << w.make_error(.cat, 'cast `${ident.value}(...)` must have exactly one argument',
						pos: call.pos
					)
					continue
				}
				code_ast.set_expr(ast.ExprId(u32(i)), ast.CastExpr{
					pos:  call.pos
					type: t
					expr: call.args[0]
				})
			}
		}
	}
}

// rewrite_array_exprs desugars array syntax into AST nodes for builtin array struct operations:
// `a := []int{}` -> `a := __new_array(0, 0, ELEM_SIZE)`
// `a := [1, 2, 3]` -> `a := __new_array(0, 3, ELEM_SIZE)` + push calls
// `a << elem` -> `a.push(&elem)` (when `a` is of type `array`)
// `a[i] = elem` -> `a.set(i, &elem)`
fn (mut c Cat) rewrite_array_exprs(mut code_ast ast.AST) {
	elem_size := bc.c_sizeof_value
	mut counter := 0

	c.rewrite_array_stmts(mut code_ast, mut code_ast.body, elem_size, mut &counter)
}

fn (mut c Cat) rewrite_array_stmts(mut code_ast ast.AST, mut body []ast.StmtId, elem_size int, mut counter &int) {
	mut new_body := []ast.StmtId{cap: body.len}

	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)

		match stmt {
			ast.DeclStmt {
				expr := code_ast.expr(stmt.value)
				if expr is ast.FnExpr {
					// Recurse into function bodies
					if expr.body != ast.c_nothing {
						fn_body_stmt := code_ast.stmt(expr.body)
						if fn_body_stmt is ast.BlockStmt {
							mut fn_body := fn_body_stmt.body.clone()
							c.rewrite_array_stmts(mut code_ast, mut fn_body, elem_size, mut
								counter)
							code_ast.set_stmt(expr.body, ast.BlockStmt{
								pos:       fn_body_stmt.pos
								body:      fn_body
								is_scoped: fn_body_stmt.is_scoped
							})
						}
					}
					new_body << stmt_id
				} else if expr is ast.ArrayInitExpr {
					extra_stmts := c.make_array_init_stmts(mut code_ast, stmt.ident, stmt.scope_id,
						expr.pos, expr, elem_size, mut counter)
					new_body << extra_stmts
				} else if elem_type := c.array_ptr_return_elem_type(code_ast, expr) {
					// Desugar `x := arr.pop()` to `__ptr := arr.pop(); x := &&__ptr`
					pos := stmt.pos
					scope_id := stmt.scope_id
					tmp_ident := '__arr_deref_${counter}'
					unsafe {
						*counter += 1
					}
					new_body << ast_decl(mut code_ast, tmp_ident, stmt.value, scope_id,
						pos)
					deref := ast_deref(mut code_ast, tmp_ident, scope_id, pos)
					// Register the result variable with the array's element type
					if mut scope := c.facts.scopes[scope_id] {
						scope.objects[stmt.ident] = types.Var{
							ident: stmt.ident
							type:  elem_type
						}
					}
					new_body << ast_decl(mut code_ast, stmt.ident, deref, scope_id, pos)
				} else {
					// Catches ArrayInitExprs nested inside non-trivial decl values,
					// e.g. `a := [[1,1,1]][0][0]` or `x := foo([1,2,3])`.
					new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.value,
						stmt.scope_id, elem_size, mut counter)
					new_body << stmt_id
				}
			}
			ast.ExprStmt {
				// Check for ArrayInitExpr anywhere in the expression tree and extract to temp vars
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr, code_ast.scope_id,
					elem_size, mut counter)
				expr := code_ast.expr(stmt.expr)
				if expr is ast.InfixExpr {
					if expr.operator.kind == .left_shift {
						left := code_ast.expr(expr.left)
						if left is ast.IdentExpr {
							key := ScopeKey.from_id(left.scope_id)
							var_opt, _ := c.facts.find_var(left.value, key)
							is_array := if var_opt != none {
								var_opt.type is types.Array
							} else {
								false
							}
							if is_array {
								scope_id := left.scope_id
								pos := expr.operator.pos()

								// Desugar `arr << val` to `__tmp := right; arr.push(&__tmp)`
								tmp_ident := '__arr_push_${counter}'
								unsafe {
									*counter += 1
								}
								new_body << ast_decl(mut code_ast, tmp_ident, expr.right,
									scope_id, pos)
								new_body << c.make_array_push_stmt(mut code_ast, left.value,
									tmp_ident, scope_id, pos)
								continue
							}
						}
					}
				} else if expr is ast.AssignExpr {
					left_expr := code_ast.expr(expr.left)
					if left_expr is ast.IndexExpr {
						target := code_ast.expr(left_expr.left)
						if target is ast.IdentExpr {
							key := ScopeKey.from_id(target.scope_id)
							var_opt, _ := c.facts.find_var(target.value, key)
							is_array := if var_opt != none {
								var_opt.type is types.Array
							} else {
								false
							}
							if is_array {
								// TODO: this is a bit clumsy:
								// Type-check before desugaring so the error points at the original assignment
								pre_errors := code_ast.errors.len
								c.check_array_index_assign(mut code_ast, expr)
								if code_ast.errors.len > pre_errors {
									new_body << stmt_id
									continue
								}

								// Desugar `arr[i] = val` to `__tmp := val; arr.set(i, &__tmp)`
								scope_id := target.scope_id
								pos := expr.operator.pos()
								tmp_ident := '__arr_set_${counter}'
								unsafe {
									*counter += 1
								}
								new_body << ast_decl(mut code_ast, tmp_ident, expr.right,
									scope_id, pos)
								new_body << c.make_array_set_stmt(mut code_ast, target.value,
									left_expr.index, tmp_ident, scope_id, pos)
								continue
							}
						}
					}
				} else if expr is ast.CallExpr {
					callee := code_ast.expr(expr.callee)
					if callee is ast.MemberExpr && callee.ident == 'insert' {
						left := code_ast.expr(callee.left)
						if left is ast.IdentExpr {
							key := ScopeKey.from_id(left.scope_id)
							var_opt, _ := c.facts.find_var(left.value, key)
							is_array := if var_opt != none {
								var_opt.type is types.Array
							} else {
								false
							}
							// Desugar `arr.insert(i, val)` to `__tmp := val; arr.insert(i, &__tmp)`
							if is_array && expr.args.len == 3 {
								scope_id := left.scope_id
								pos := callee.pos
								val_expr := code_ast.expr(expr.args[2])
								already_addr_of := if val_expr is ast.PrefixExpr {
									val_expr.operator.kind == .amp
								} else {
									false
								}
								if already_addr_of && val_expr is ast.PrefixExpr {
									inner := code_ast.expr(val_expr.right)
									if inner is ast.UnionOrStructInitExpr && expr.args.len >= 3 {
										// `a.insert(i, &Type{})` -> `__tmp := &Type{}; a.insert(i, &__tmp)`
										// Keep the &Type{} so rewrite_heap_struct_inits makes __tmp a pointer
										tmp_ident := '__arr_insert_${counter}'
										unsafe {
											*counter += 1
										}
										new_body << ast_decl(mut code_ast, tmp_ident,
											expr.args[2], scope_id, pos)
										addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast,
											tmp_ident, scope_id, pos), pos)
										call := ast_call(mut code_ast, expr.callee, [
											expr.args[0],
											expr.args[1],
											addr_of,
										], expr.scope_id, pos)
										new_body << ast_expr_stmt(mut code_ast, call,
											stmt.pos)
										continue
									}
								} else if !already_addr_of {
									tmp_ident := '__arr_insert_${counter}'
									unsafe {
										*counter += 1
									}
									new_body << ast_decl(mut code_ast, tmp_ident, expr.args[2],
										scope_id, pos)
									addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast,
										tmp_ident, scope_id, pos), pos)
									call := ast_call(mut code_ast, expr.callee, [
										expr.args[0],
										expr.args[1],
										addr_of,
									], expr.scope_id, pos)
									new_body << ast_expr_stmt(mut code_ast, call, stmt.pos)
									continue
								}
							}
						}
					}
				}
				new_body << stmt_id
			}
			ast.PrintStmt {
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr, code_ast.scope_id,
					elem_size, mut counter)
				new_body << stmt_id
			}
			ast.ReturnStmt {
				if stmt.expr != ast.c_nothing {
					new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr,
						code_ast.scope_id, elem_size, mut counter)
				}
				new_body << stmt_id
			}
			ast.AssertStmt {
				new_body << c.extract_array_inits_from_expr(mut code_ast, stmt.expr, code_ast.scope_id,
					elem_size, mut counter)
				new_body << stmt_id
			}
			ast.ForStmt {
				if stmt.style == .for_in_array {
					new_body << c.make_for_in_array_stmts(mut code_ast, stmt, elem_size, mut
						counter)
					continue
				}
				// Makes sure nested array syntax, inside the loop body, is rewritten also
				body_stmt := code_ast.stmt(stmt.body)
				if body_stmt is ast.BlockStmt {
					mut nested := body_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size, mut counter)
					code_ast.set_stmt(stmt.body, ast.BlockStmt{
						pos:       body_stmt.pos
						body:      nested
						is_scoped: body_stmt.is_scoped
					})
				}
				new_body << stmt_id
			}
			ast.BlockStmt {
				mut nested := stmt.body.clone()
				c.rewrite_array_stmts(mut code_ast, mut nested, elem_size, mut counter)
				code_ast.set_stmt(stmt_id, ast.BlockStmt{
					pos:       stmt.pos
					body:      nested
					is_scoped: stmt.is_scoped
				})
				new_body << stmt_id
			}
			ast.ContextPushStmt {
				body_stmt := code_ast.stmt(stmt.body)
				if body_stmt is ast.BlockStmt {
					mut nested := body_stmt.body.clone()
					c.rewrite_array_stmts(mut code_ast, mut nested, elem_size, mut counter)
					code_ast.set_stmt(stmt.body, ast.BlockStmt{
						pos:       body_stmt.pos
						body:      nested
						is_scoped: body_stmt.is_scoped
					})
				}
				new_body << stmt_id
			}
			else {
				new_body << stmt_id
			}
		}
	}
	body.clear()
	body << new_body
}

// array_ptr_return_elem_type checks if an expression is a method call on an array variable
// that returns &void (e.g., pop). Returns the array's element type if so.
fn (c &Cat) array_ptr_return_elem_type(code_ast ast.AST, expr ast.Expr) ?types.Type {
	if expr is ast.CallExpr {
		callee := code_ast.expr(expr.callee)
		if callee is ast.MemberExpr {
			if callee.ident == 'pop' {
				left := code_ast.expr(callee.left)
				if left is ast.IdentExpr {
					key := ScopeKey.from_id(left.scope_id)
					var_opt, _ := c.facts.find_var(left.value, key)
					if var_opt != none {
						if var_opt.type is types.Array {
							return var_opt.type.value_type
						}
					}
				}
			}
		}
	}
	return none
}

// extract_array_inits_from_expr walks an expression tree and replaces any ArrayInitExpr
// nodes in-place with IdentExpr references to generated temp variables.
// Returns the DeclStmts for those temp arrays (to be inserted before the containing statement).
fn (mut c Cat) extract_array_inits_from_expr(mut code_ast ast.AST, expr_id ast.ExprId, scope_id string, elem_size int, mut counter &int) []ast.StmtId {
	mut stmts := []ast.StmtId{}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.ArrayInitExpr {
			arr_ident := '__arr_expr_${counter}'
			unsafe {
				*counter += 1
			}
			stmts << c.make_array_init_stmts(mut code_ast, arr_ident, scope_id, expr.pos,
				expr, elem_size, mut counter)
			code_ast.set_expr(expr_id, ast.IdentExpr{
				value:    arr_ident
				scope_id: scope_id
				pos:      expr.pos
			})
		}
		ast.IndexExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.left, scope_id,
				elem_size, mut counter)
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.index, scope_id,
				elem_size, mut counter)
		}
		ast.MemberExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.left, scope_id,
				elem_size, mut counter)
		}
		ast.CallExpr {
			for arg in expr.args {
				stmts << c.extract_array_inits_from_expr(mut code_ast, arg, scope_id,
					elem_size, mut counter)
			}
		}
		ast.InfixExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.left, scope_id,
				elem_size, mut counter)
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.right, scope_id,
				elem_size, mut counter)
		}
		ast.GroupExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.expr, scope_id,
				elem_size, mut counter)
		}
		ast.PrefixExpr {
			stmts << c.extract_array_inits_from_expr(mut code_ast, expr.right, scope_id,
				elem_size, mut counter)
		}
		else {}
	}
	return stmts
}

// make_array_init_stmts generates the DeclStmt + push stmts for an array initialization.
// Returns a list of StmtIds to insert before the consuming statement.
fn (mut c Cat) make_array_init_stmts(mut code_ast ast.AST, arr_ident string, scope_id string, pos w.Pos, expr ast.ArrayInitExpr, elem_size int, mut counter &int) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 1 + expr.exprs.len * 2}

	// arr := __new_array(0, cap, elem_size)
	call := ast_fn_call(mut code_ast, '__new_array', [
		ast_literal(mut code_ast, .integer, '0', pos),
		ast_literal(mut code_ast, .integer, '${expr.exprs.len}', pos),
		ast_literal(mut code_ast, .integer, '${elem_size}', pos),
	], scope_id, pos)
	stmts << ast_decl(mut code_ast, arr_ident, call, scope_id, pos)

	// Register the array variable in facts so the compiler can resolve .push() etc.
	if mut scope := c.facts.scopes[scope_id] {
		scope.objects[arr_ident] = types.Var{
			ident: arr_ident
			type:  types.Array{
				value_type: expr.type
			}
		}
	}

	// For each element, generate: __tmp := elem; arr.push(&__tmp)
	for elem_expr_id in expr.exprs {
		stmts << c.extract_array_inits_from_expr(mut code_ast, elem_expr_id, scope_id,
			elem_size, mut counter)
		tmp_ident := '__arr_init_${counter}'
		unsafe {
			*counter += 1
		}
		stmts << ast_decl(mut code_ast, tmp_ident, elem_expr_id, scope_id, pos)
		stmts << c.make_array_push_stmt(mut code_ast, arr_ident, tmp_ident, scope_id,
			pos)
	}

	return stmts
}

// make_array_push_stmt generates `arr.push(&tmp_ident)`
fn (_ &Cat) make_array_push_stmt(mut code_ast ast.AST, arr_ident string, tmp_ident string, scope_id string, pos w.Pos) ast.StmtId {
	addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	call := ast_method_call(mut code_ast, arr_ident, 'push', [addr_of], scope_id, pos)
	return ast_expr_stmt(mut code_ast, call, pos)
}

// make_array_set_stmt generates `arr.set(i, &tmp_ident)`.
fn (_ &Cat) make_array_set_stmt(mut code_ast ast.AST, arr_ident string, index_expr ast.ExprId, tmp_ident string, scope_id string, pos w.Pos) ast.StmtId {
	addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	call := ast_method_call(mut code_ast, arr_ident, 'set', [index_expr, addr_of], scope_id,
		pos)
	return ast_expr_stmt(mut code_ast, call, pos)
}

// make_for_in_array_stmts desugars `for [key,] val in <expr> { body }` into:
// ```
//   __for_arr_N := <iterable>
//   __for_len_N := __for_arr_N.len
//   for <idx> in 0..__for_len_N { val := __for_arr_N[<idx>]; body }
// ```
// where <idx> is the user's key_ident if provided (and not `_`), otherwise a
// generated name. `_` in either position means "don't bind".
fn (mut c Cat) make_for_in_array_stmts(mut code_ast ast.AST, stmt ast.ForStmt, elem_size int, mut counter &int) []ast.StmtId {
	mut stmts := []ast.StmtId{cap: 3}
	scope_id := code_ast.scope_id
	pos := stmt.pos

	// Handle `for x in [1,2,3]`
	stmts << c.extract_array_inits_from_expr(mut code_ast, stmt.cond, scope_id, elem_size, mut
		counter)

	// __for_arr_N := <iterable>
	arr_tmp := '__for_arr_${counter}'
	unsafe {
		*counter += 1
	}
	stmts << ast_decl(mut code_ast, arr_tmp, stmt.cond, scope_id, pos)

	// Try to determine the element type for type registering
	mut elem_type := types.c_type_unknown
	cond_expr := code_ast.expr(stmt.cond)
	if cond_expr is ast.IdentExpr {
		key := ScopeKey.from_id(cond_expr.scope_id)
		var_opt, _ := c.facts.find_var(cond_expr.value, key)
		if v := var_opt {
			if v.type is types.Array {
				elem_type = v.type.value_type
			}
		}
	}
	if mut scope := c.facts.scopes[scope_id] {
		scope.objects[arr_tmp] = types.Var{
			ident: arr_tmp
			type:  types.Array{
				value_type: elem_type
			}
		}
	}

	// __for_len_N := __for_arr_N.len
	len_tmp := '__for_len_${counter}'
	unsafe {
		*counter += 1
	}
	arr_ident_for_len := ast_ident(mut code_ast, arr_tmp, scope_id, pos)
	len_access := ast_member(mut code_ast, arr_ident_for_len, 'len', scope_id, pos)
	stmts << ast_decl(mut code_ast, len_tmp, len_access, scope_id, pos)
	if mut scope := c.facts.scopes[scope_id] {
		scope.objects[len_tmp] = types.Var{
			ident: len_tmp
			type:  types.primitive(.int).as_type()
		}
	}

	// index ident: `<key>`, unless '' or `_` (ignore)
	is_generated_idx := stmt.key_ident == '' || stmt.key_ident == w.c_ignore_ident
	idx_ident := if is_generated_idx {
		gen := '__for_idx_${counter}'
		unsafe {
			*counter += 1
		}
		gen
	} else {
		stmt.key_ident
	}

	// new body: prepend `val := __for_arr_N[idx_ident]` unless ignored
	skip_val := stmt.ident == w.c_ignore_ident
	mut original_body := []ast.StmtId{}
	body_stmt := code_ast.stmt(stmt.body)
	body_scope := if body_stmt is ast.BlockStmt {
		original_body = body_stmt.body.clone()
		body_stmt.is_scoped
	} else {
		original_body = [stmt.body]
		false
	}
	c.rewrite_array_stmts(mut code_ast, mut original_body, elem_size, mut counter)

	mut new_body_stmts := []ast.StmtId{cap: original_body.len + 1}
	if !skip_val {
		val_arr_ident := ast_ident(mut code_ast, arr_tmp, scope_id, pos)
		val_idx_ident := ast_ident(mut code_ast, idx_ident, scope_id, pos)
		idx_expr := ast_index(mut code_ast, val_arr_ident, val_idx_ident, pos)
		new_body_stmts << ast_decl(mut code_ast, stmt.ident, idx_expr, scope_id, pos)
	}
	new_body_stmts << original_body

	new_block := code_ast.make_stmt(ast.BlockStmt{
		pos:       pos
		body:      new_body_stmts
		is_scoped: body_scope
	})

	zero := ast_literal(mut code_ast, .integer, '0', pos)
	len_ident := ast_ident(mut code_ast, len_tmp, scope_id, pos)
	stmts << code_ast.make_stmt(ast.ForStmt{
		pos:   pos
		cond:  zero
		incr:  len_ident
		body:  new_block
		style: .for_in_range
		ident: idx_ident
	})
	return stmts
}

fn (mut c Cat) rewrite_heap_struct_inits(mut code_ast ast.AST) {
	mut counter := 0
	c.rewrite_heap_struct_stmts(mut code_ast, mut code_ast.body, mut &counter)
}

// rewrite_heap_struct_stmts desugars `p := &Type{...}` into `__heap_N := Type{...}; p := &__heap_N`.
fn (mut c Cat) rewrite_heap_struct_stmts(mut code_ast ast.AST, mut body []ast.StmtId, mut counter &int) {
	mut new_body := []ast.StmtId{cap: body.len}

	for stmt_id in body {
		stmt := code_ast.stmt(stmt_id)

		if stmt is ast.DeclStmt {
			new_body << c.try_rewrite_heap_decl(mut code_ast, stmt_id, stmt, mut counter)
			continue
		}
		new_body << stmt_id
	}
	body.clear()
	body << new_body
}

fn (mut c Cat) try_rewrite_heap_decl(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.DeclStmt, mut counter &int) []ast.StmtId {
	expr := code_ast.expr(stmt.value)

	if expr is ast.FnExpr {
		if expr.body != ast.c_nothing {
			fn_body_stmt := code_ast.stmt(expr.body)
			if fn_body_stmt is ast.BlockStmt {
				mut fn_body := fn_body_stmt.body.clone()
				c.rewrite_heap_struct_stmts(mut code_ast, mut fn_body, mut counter)
				code_ast.set_stmt(expr.body, ast.BlockStmt{
					pos:       fn_body_stmt.pos
					body:      fn_body
					is_scoped: fn_body_stmt.is_scoped
				})
			}
		}
		return [stmt_id]
	}

	if expr is ast.PrefixExpr {
		if expr.operator.kind == .amp {
			right := code_ast.expr(expr.right)
			if right is ast.UnionOrStructInitExpr {
				return c.desugar_heap_init(mut code_ast, stmt_id, stmt, expr, right, mut
					counter)
			}
		}
	}
	return [stmt_id]
}

fn (mut c Cat) desugar_heap_init(mut code_ast ast.AST, stmt_id ast.StmtId, stmt ast.DeclStmt, expr ast.PrefixExpr, right ast.UnionOrStructInitExpr, mut counter &int) []ast.StmtId {
	pos := stmt.pos
	scope_id := stmt.scope_id
	tmp_ident := '__heap_${counter}'
	unsafe {
		*counter += 1
	}
	mut result := []ast.StmtId{cap: 2}
	result << ast_decl(mut code_ast, tmp_ident, expr.right, scope_id, pos)

	struct_ident := right.type_ident
	if mut scope := c.facts.scopes[scope_id] {
		_, scope_def := c.facts.find_type_or_error(struct_ident, ScopeKey.from_id(scope_id)) or {
			return [stmt_id]
		}
		scope.objects[tmp_ident] = types.Var{
			ident: tmp_ident
			type:  types.TRef{
				scope_id: scope_def.name
				ident:    struct_ident
			}
		}
	}

	addr_of := ast_addr_of(mut code_ast, ast_ident(mut code_ast, tmp_ident, scope_id,
		pos), pos)
	result << ast_decl(mut code_ast, stmt.ident, addr_of, scope_id, pos)
	return result
}

// rewrite rewrites the program AST in various ways that makes the program more reliable.
pub fn (mut c Cat) rewrite(mut code_ast ast.AST, config FinalizeConfig) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}') }
	}

	mut facts := c.facts

	c.rewrite_enum_value_exprs(mut code_ast)
	c.rewrite_alias_calls(mut code_ast)
	c.rewrite_array_exprs(mut code_ast)
	c.rewrite_heap_struct_inits(mut code_ast)

	mut fn_decls := []DeclStmtSortInfo{}

	facts.stats.usages.clear()
	c.usage_collect(mut code_ast)

	// usages := unsafe { &facts.stats.usages }// .clone()
	usages := facts.stats.usages.clone()
	call_s := facts.calls()

	// TODO: these are important sanity checks to have, but expensive...
	for k in call_s.keys() {
		for mod_name in facts.modules.keys() {
			// Check for doubled module segments like "mod.mod." or "mod.mod" at end of key.
			// Use ".mod.mod." with surrounding dots to avoid false positives on identifiers
			// that happen to start with the module name (e.g. "mem.memcpy" matching "mem.mem").
			doubled := '${mod_name}.${mod_name}'
			assert !k.contains('.${doubled}.') && !k.ends_with('.${doubled}')
		}

		// if k.count('main.main') > 0 {
		// 	dump(k)
		// }
		// assert k.count('main.main') == 0
	}

	// TODO: `facts.stats.usage` probably is a better fit and metric; find a better way to remove unused stuff from the AST...
	// The type system can be used to locate functions also... Currently all tests pass since the effects of `new_program_body`
	// is not tested
	mut new_program_body := []ast.StmtId{cap: code_ast.body.len}
	for stmt_id in code_ast.body {
		stmt := code_ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			fn_expr_resolved := code_ast.expr(stmt.value)
			if fn_expr_resolved is ast.FnExpr {
				ssk := fn_expr_resolved.scope_id()
				for _, calls in usages {
					if call := calls[ssk] {
						if call.is_recursive {
							continue
						}
					}
				}
				fn_decls << DeclStmtSortInfo{
					decl_stmt: stmt
					fn_expr:   fn_expr_resolved
					ident:     ssk
					usage:     call_s[ssk]
				}
			} else {
				new_program_body << stmt_id
			}
		} else {
			new_program_body << stmt_id
		}
	}

	$if trace_facts ? {
		eprintln('> facts === PRE COMPILE TIME (${code_ast.type} "${code_ast.scope_id}") ===')
		if usages.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in call_s {
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
		if fn_decls.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") functions heat:')
		} else {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") functions heat (no fn declarations)')
		}
		for fn_decl in fn_decls {
			eprintln('>  * ${fn_decl.ident} references: ${fn_decl.usage.references} calls: ${
				fn_decl.usage.ct_calls + fn_decl.usage.rt_calls} (${fn_decl.usage.ct_calls} comptime / ${fn_decl.usage.rt_calls} runtime)')
		}
	}

	for fn_decl in fn_decls {
		include_function := fn_decl.usage.rt_calls > 0 || fn_decl.usage.references > 0
			|| fn_decl.ident == w.c_main_fn_scope_id
		if !include_function {
			facts.mark(ast.Expr(fn_decl.fn_expr), .unused)
		} else {
			new_program_body << code_ast.make_stmt(fn_decl.decl_stmt)
			facts.mark(ast.Expr(fn_decl.fn_expr), .used)
		}
	}

	// Inject builtin module's non-foreign functions (e.g. alloc/dealloc)
	// so the runtime compiler sees them as globals.
	mut builtin_stmts := []ast.StmtId{}
	if builtin_ast := c.facts.modules[w.c_builtin_ident] {
		// Merge builtin pools into code_ast (properly offsets all IDs)
		merged_bi_body := code_ast.merge(&builtin_ast)
		for merged_bi_id in merged_bi_body {
			bi_stmt := code_ast.stmt(merged_bi_id)
			if bi_stmt is ast.DeclStmt {
				bi_value := code_ast.expr(bi_stmt.value)
				if bi_value is ast.FnExpr {
					if bi_value.foreign == none {
						builtin_stmts << merged_bi_id
					}
				} else {
					builtin_stmts << merged_bi_id
				}
			} else {
				builtin_stmts << merged_bi_id
			}
		}
	}

	// TODO: remove unused fn decls for scripts (!facts.code.has_fn_main)
	if facts.code.has_fn_main {
		// program mode (has `fn main()`)

		// TODO: this sorting should be done *before* `imports` since then all code will be compilable from there?
		code_ast.body.clear()
		for bi_stmt_id in builtin_stmts {
			code_ast.body << bi_stmt_id
		}
		for stmt_id in new_program_body {
			code_ast.body << stmt_id
		}

		// Initialize the implicit context before calling main (only if context is used)
		if facts.code.has_context {
			code_ast.body << make_context_init_stmt(mut code_ast, code_ast.scope_id)
		}

		code_ast.body << code_ast.make_stmt(ast.ExprStmt{
			expr: code_ast.make_expr(ast.CallExpr{
				callee:   code_ast.make_expr(ast.IdentExpr{
					value:    w.c_main_fn_ident
					scope_id: w.c_main_fn_scope
				})
				scope_id: w.c_main_fn_scope
			})
		})
		facts.update_usage(w.c_main_fn_scope, w.c_main_fn_scope_id, references: 1, rt_calls: 1)
	} else {
		// script mode (has no `fn main()`)

		// TODO:script mode special-cases litter the entire code-base. It sucks, but UX will suffer...

		// Remove unused method decls from body. Preserve original statement order.
		mut script_body := []ast.StmtId{cap: code_ast.body.len}
		for stmt_id in code_ast.body {
			stmt := code_ast.stmt(stmt_id)
			if stmt is ast.DeclStmt {
				fn_expr := code_ast.expr(stmt.value)
				if fn_expr is ast.FnExpr {
					if fn_expr.is_method {
						ssk := fn_expr.scope_id()
						if usage := call_s[ssk] {
							if usage.rt_calls > 0 || usage.references > 0 {
								script_body << stmt_id
							}
						}
						continue
					}
				}
			}
			script_body << stmt_id
		}

		// Determine which builtin functions are used
		mut needed_bi_idents := map[string]bool{}
		mut bi_fn_by_ident := map[string]string{} // ident -> scope_id
		for bi_stmt_id in builtin_stmts {
			bi_stmt := code_ast.stmt(bi_stmt_id)
			if bi_stmt is ast.DeclStmt {
				bi_fn := code_ast.expr(bi_stmt.value)
				if bi_fn is ast.FnExpr {
					ssk := bi_fn.scope_id()
					bi_fn_by_ident[bi_stmt.ident] = ssk
					if usage := call_s[ssk] {
						if usage.rt_calls > 0 || usage.references > 0 {
							needed_bi_idents[bi_stmt.ident] = true
						}
					}
				}
			}
		}

		// Scan expressions for references to builtins from included scopes
		mut included_scopes := []string{}
		for ident, _ in needed_bi_idents {
			if ssk := bi_fn_by_ident[ident] {
				included_scopes << ssk
			}
		}
		for sb_id in script_body {
			sb_stmt := code_ast.stmt(sb_id)
			if sb_stmt is ast.DeclStmt {
				sb_fn := code_ast.expr(sb_stmt.value)
				if sb_fn is ast.FnExpr {
					included_scopes << sb_fn.scope_id()
				}
			}
		}
		mut scope_prefixes := []string{cap: included_scopes.len}
		for inc_scope in included_scopes {
			scope_prefixes << '${inc_scope}.'
		}
		for i := 1; i < code_ast.exprs.len; i++ {
			e := code_ast.exprs[i]
			if e is ast.IdentExpr {
				if e.value in bi_fn_by_ident && e.value !in needed_bi_idents {
					for j, inc_scope in included_scopes {
						if e.scope_id == inc_scope || e.scope_id.starts_with(scope_prefixes[j]) {
							needed_bi_idents[e.value] = true
							break
						}
					}
				}
			}
		}

		// Assemble needed builtins, then context init, then script body.
		code_ast.body.clear()
		for bi_stmt_id in builtin_stmts {
			bi_stmt := code_ast.stmt(bi_stmt_id)
			if bi_stmt is ast.DeclStmt {
				if code_ast.expr(bi_stmt.value) is ast.FnExpr {
					if bi_stmt.ident !in needed_bi_idents {
						continue
					}
				}
			}
			code_ast.body << bi_stmt_id
		}

		if facts.code.has_context {
			code_ast.body << make_context_init_stmt(mut code_ast, code_ast.scope_id)
		}
		for stmt_id in script_body {
			code_ast.body << stmt_id
		}
	}
}

// TODO: make genralized way for the CAT generate `AST` nodes from code snippets? I.e. spin up a lexer and parser
// with separate facts? Maybe put in a cat/gen.v file?

// make_context_init_stmt generates `AST` nodes for `context = Context{user_index: 0, user_data: nil}`.
// This initializes the implicit context at the start of the program/script.
fn make_context_init_stmt(mut code_ast ast.AST, scope_id string) ast.StmtId {
	// `Context{user_index: 0, user_data: nil}`
	fields := [
		ast.KeyValueExpr{
			key:   code_ast.make_expr(ast.IdentExpr{
				value:    'user_index'
				scope_id: scope_id
			})
			value: code_ast.make_expr(ast.BasicLitExpr{
				kind:  .integer
				value: '0'
			})
		},
		ast.KeyValueExpr{
			key:   code_ast.make_expr(ast.IdentExpr{
				value:    'user_data'
				scope_id: scope_id
			})
			value: code_ast.make_expr(ast.NilExpr{})
		},
	]
	return code_ast.make_stmt(ast.ExprStmt{
		expr: code_ast.make_expr(ast.AssignExpr{
			left:     code_ast.make_expr(ast.ContextExpr{})
			operator: token.make(.assign, '=', w.Pos{})
			right:    code_ast.make_expr(ast.UnionOrStructInitExpr{
				type_ident: w.c_builtin_context_ident
				fields:     fields
			})
		})
	})
}

@[params; if trace_parser ?]
struct TraceOptions {
	custom string
}

@[if trace_comptime ?]
pub fn (mut c Cat) trace(pre string, fn_name string, opts TraceOptions) {
	prefix := c.wtrace.indent(pre)
	custom := if opts.custom != '' { ' ${opts.custom}' } else { '' }
	eprintln('${prefix} ${fn_name}${custom}')
}
