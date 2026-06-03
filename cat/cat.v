// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// The CAT: "Check And Transform"
module cat

import w
import w.ast
import w.dag
import w.facts as _ { AccessTable, Facts, ScopeKey }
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
	if saved_outer_key.s.len >= 1 {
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
		c.resolve_fixed_array_sizes(mut code_ast)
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
						if parameter.type !is types.Primitive && parameter.type.refs() == 0 {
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

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *BEFORE* (${code_ast.type} "${code_ast.scope_id}") ===')
		calls := facts.calls()
		if calls.len > 0 {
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

	// Some nodes e.g. `$run` is rewritten during comptime, and the `rewrite` stage adds/removes various things e.g. `main()`.
	// So the access_table will inherently in many cases be different at this point.
	// TODO: at least assert that *some* access numbers *BEFORE* a clean run is the same as *AFTER* this will ensure data integrity.
	facts.access_table = AccessTable{}
	c.resolve_access(mut code_ast)

	$if trace_facts ? {
		eprintln('> facts === POST COMPILE TIME *AFTER* (${code_ast.type} "${code_ast.scope_id}") ===')
		calls_after := facts.calls()
		if calls_after.len > 0 {
			eprintln('> facts (${code_ast.type} "${code_ast.scope_id}") used functions:')
		}
		for ident, usage in calls_after {
			assert usage.ct_calls == 0
			eprintln('>  * ${ident} references: ${usage.references} calls: ${usage.ct_calls +
				usage.rt_calls} (${usage.ct_calls} comptime / ${usage.rt_calls} runtime)')
		}
	}
}

fn (mut c Cat) fill_union_or_struct_init_defaults(mut code_ast ast.AST) {
	mut facts := c.facts
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr is ast.UnionOrStructInitExpr {
			// NOTE: is this needed?
			// if expr.type_ident == w.c_deferred_struct_type_ident {
			// 	continue
			// }
			type_opt, scope := facts.find_type(expr.type_ident, ScopeKey.from_id(expr.origin_scope_id))
			if type_type := type_opt {
				if type_type is types.Struct {
					fqi := '${scope.name}.${expr.type_ident}'
					mut sie := expr
					for field in type_type.fields {
						if !sie.has_field(code_ast, field.ident) {
							resolved_field := types.Field{
								ident:        field.ident
								type:         facts.resolve_type(field.type, ScopeKey.from_id(scope.name),
									ptr:   false
									alias: true
								)
								default_expr: field.default_expr
							}
							sie.add_field(mut code_ast, field.ident, fqi, ast.field_default_expr(mut code_ast,
								resolved_field, scope.name))
						}
					}
					code_ast.set_expr(ast.ExprId(u32(i)), sie)
				} else if type_type is types.Union {
					// For unions, only fill with first field's default if no fields provided
					mut sie := expr
					if sie.fields.len == 0 && type_type.fields.len > 0 {
						fqi := '${scope.name}.${expr.type_ident}'
						field := type_type.fields[0]
						resolved_field := types.Field{
							ident:        field.ident
							type:         facts.resolve_type(field.type, ScopeKey.from_id(scope.name),
								ptr:   false
								alias: true
							)
							default_expr: field.default_expr
						}
						sie.add_field(mut code_ast, field.ident, fqi, ast.field_default_expr(mut code_ast,
							resolved_field, scope.name))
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
