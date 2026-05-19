// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
module cat

import w
import w.ast
import w.dag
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

// merge_and_restore_key merges `src` into `c.facts` and resets `c.facts.key`.
fn (mut c Cat) merge_and_restore_key(src &Facts) ! {
	saved_outer_key := c.facts.key
	c.facts.merge(src)!
	c.facts.default_key()
	if saved_outer_key.s.len >= 2 {
		c.facts.key = saved_outer_key
	}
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
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.comptime_checker) {
		c.comptime_checker(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.comptime) {
		c.comptime(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.resolve_types) {
		c.resolve_types(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.rewrite) {
		c.rewrite(mut code_ast, config)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.post_comptime) {
		c.post_comptime(mut code_ast, config)
		if code_ast.has_errors() {
			return
		}
	}

	if config.stages.has(.checker) {
		c.checker = Checker{} // reset the checker state from the comptime run
		c.checker(mut code_ast)!
		if code_ast.has_errors() {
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

					if !fn_expr.is_method {
						caller_fqi := '${stmt.scope_id}.${stmt.ident}'
						c.facts.solver.add_once(caller_fqi, [])
						c.collect_decl_deps_stmt(code_ast, fn_expr.body, caller_fqi, stmt.scope_id,
							false)
					}

					for parameter in fn_expr.params {
						if parameter.type !is types.Primitive && parameter.type !is types.Pointer {
							type_fqi := '${stmt.scope_id}.${parameter.type.ident(ptr: false)}'
							c.facts.solver.add_once('${type_fqi}.${stmt.ident}', [
								type_fqi,
							])
						}
					}
				} else {
					caller_fqi := '${stmt.scope_id}.${stmt.ident}'
					c.facts.solver.add_once(caller_fqi, [])
					c.collect_decl_deps_expr(code_ast, stmt.value, caller_fqi, stmt.scope_id,
						true)
				}
			}
			ast.UnionOrStructDeclStmt {
				caller_fqi := '${stmt.scope_id}.${stmt.ident}'
				c.facts.solver.add_once(caller_fqi, [])
				for field in stmt.fields {
					c.collect_decl_deps_expr(code_ast, field.default, caller_fqi, stmt.scope_id,
						true)
				}
			}
			ast.EnumDeclStmt {
				caller_fqi := '${stmt.scope_id}.${stmt.ident}'
				c.facts.solver.add_once(caller_fqi, [])
				for field in stmt.fields {
					c.collect_decl_deps_expr(code_ast, field.value, caller_fqi, stmt.scope_id,
						true)
				}
			}
			ast.AliasDeclStmt {
				c.facts.solver.add_once('${stmt.scope_id}.${stmt.ident}', [])
			}
			else {}
		}
	}
	if code_ast.has_errors() {
		return
	}

	// Register top-level types, before compile time runs
	c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
	if code_ast.has_errors() {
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
	if resolved is types.Array {
		if method_scope_id := c.facts.scope_id_of_user_array_method(key, resolved.ident(),
			callee_ident)
		{
			c.facts.update_usage(hit_scope_id, method_scope_id, usage)
			return true
		}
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
// usage_collect iterates directly over the AST exprs pool to collect usage statistics.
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
						scope.update(stmt.ident, types.Type(st)) or {
							if stmt.ident != w.c_builtin_context_ident {
								// TODO: we should panic and fix these
								// panic('(${@FILE_LINE}) error updating type "${stmt.ident}" in scope: ${err.msg()}')
							}
						}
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
						scope.update(stmt.ident, types.Type(ut)) or {
							if stmt.ident != w.c_builtin_context_ident {
								// TODO: we should panic and fix these
								// panic('(${@FILE_LINE}) error updating type "${stmt.ident}" in scope: ${err.msg()}')
							}
						}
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
