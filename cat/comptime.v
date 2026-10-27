// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.lexer
import w.parser
import w.token
import w.facts as _ { Facts, Scope, ScopeKey, Stats }
import w.types
import w.errors
import os
import strconv

$if time_cat ? || time_all ? {
	import time
}

// TODO: hack for passing information around for missing `-d ...` logic.
// TODO: make this not rely on ErrorExpr...
const c_missing_define_error_origin = 'cat.comptime.missing_define'

const c_comptime_max_walks = $d('comptime_max_walks', 10)

const c_comptime_max_calls = $d('comptime_max_calls', 10)

// comptime resolves all compile-time constructs in the AST.
pub fn (mut c Cat) comptime(mut code_ast ast.AST) ! {
	c.comptime_calls++
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}

	if c.facts.stats.comptime.const_expr > 0 {
		// compile-time const exprs should always be converted to their literal values ASAP
		c.comptime_const_expr(mut code_ast)!
	}
	assert c.facts.stats.comptime.const_expr == 0

	c.sort_top_level_orders(mut code_ast)!
	if code_ast.has_errors() {
		return
	}
	if c.facts.stats.comptime.total() == 0 {
		return
	}

	if c.comptime_calls > c_comptime_max_calls {
		return error('(${@FILE_LINE}) too much recursion (> ${c_comptime_max_calls} calls), that usually means some compile time logic does not resolve as it should. Here is the stats:\n${c.facts.stats.comptime}')
	}

	// resolve top-level
	if_stmts := c.facts.stats.comptime.if_stmt
	c.comptime_top_level(mut code_ast)!
	if code_ast.has_errors() {
		return
	}
	if c.facts.stats.comptime.if_stmt < if_stmts {
		c.sort_top_level_orders(mut code_ast)!
	}

	c.collect_poly_templates(mut code_ast)
	if code_ast.has_errors() {
		return
	}

	// Walk non-top-level AST nodes
	c.comptime_walk(mut code_ast)!
	if code_ast.has_errors() {
		return
	}

	if c.facts.stats.comptime.pending() > 0 {
		// if there is still unresolved comptime AST nodes, call recursively
		c.comptime(mut code_ast)!
		if code_ast.has_errors() {
			return
		}
	}
}

pub fn (mut c Cat) comptime_top_level(mut code_ast ast.AST) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) { eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')} (${code_ast.type} "${code_ast.scope_id}")') }
	}

	// Build resolved body directly in code_ast.body so that each $run resolves to the body
	// being processed instead of unresolved CompTimeExpr nodes.
	mut work := code_ast.body.clone()
	code_ast.body.clear()
	mut idx := 0
	for idx < work.len {
		stmt_id := work[idx]
		idx++
		if c.facts.stats.comptime.total() == 0 {
			// No more comptime constructs, append remaining stmts
			code_ast.body << work[idx - 1..]
			break
		}
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.CompTimeStmt {
				match stmt.ident {
					.load, .code {
						// .load / .code result in new AST nodes
						if stmt.ident == .load {
							c.facts.stats.comptime.load_stmt--
						} else {
							c.facts.stats.comptime.code_stmt--
						}
						variant := if stmt.ident == .load {
							LoadOrCode.load
						} else {
							LoadOrCode.code
						}
						loaded_ids := c.comptime_load_code(mut code_ast, stmt, variant) or {
							if err.msg() == c_import_errors_reported {
								return err
							}
							return error('(${@FILE_LINE}) CompTimeStmt "${stmt.ident}" failed: ${err.msg()}')
						}
						for lid in loaded_ids {
							c.track_top_level_deps(code_ast, lid)
						}
						for j, lid in loaded_ids {
							work.insert(idx + j, lid)
						}
						code_ast.delete_stmt(stmt_id)
					}
					.import {
						// .import results in a module AST added to internal `facts.modules`
						c.comptime_import(mut code_ast, stmt) or {
							if err.msg() != c_import_errors_reported {
								code_ast.error(err.msg(), pos: stmt.pos)
							}
							return
						}
						code_ast.delete_stmt(stmt_id)
					}
					.if {
						// .if results in new AST nodes (the body of the evaluation).
						// Any comptime statements in them should execute in statement order
						c.facts.stats.comptime.if_stmt--
						body_ids := c.comptime_if(mut code_ast, stmt) or {
							c.comptime_if_error(mut code_ast, stmt.pos)
							return
						}
						c.resolve_types_in(mut code_ast, body_ids, ScopeKey.from_id(code_ast.scope_id))!
						for j, bid in body_ids {
							work.insert(idx + j, bid)
						}
					}
					.println, .print, .eprintln, .eprint {
						c.comptime_stmt_print(mut code_ast, stmt, stmt.ident)
						// `$print(ln)|$eprint(ln)` nodes are printed and then removed
					}
					.error {
						c.comptime_stmt_error(mut code_ast, stmt)
						// `$error` emits a compile error and is removed. Nothing should keep executing after it at compile time
						if idx < work.len {
							code_ast.body << work[idx..]
						}
						return
					}
					// CompTimeExpr can not be top-level, but it can be part of a CompTimeStmt
					else {
						code_ast.body << stmt_id
					}
				}
			}
			ast.DeclStmt {
				value_expr := code_ast.expr(stmt.value)
				// TODO: Resolve module.member references

				mut val := stmt.value
				mut hint := stmt.type_hint
				if value_expr is ast.CompTimeExpr {
					match value_expr.ident {
						.run {
							// `var := $run fn()` is invalid; emit error directly
							if !stmt.hints.has(.const) {
								inner_expr := code_ast.expr(value_expr.expr)
								end_pos := if inner_expr is ast.CallExpr {
									inner_expr.end_pos(&code_ast)
								} else {
									inner_expr.pos_bug()
								}
								code_ast.errors << w.make_error(.cat, 'can not assign compile time value to runtime variable, use `::` for declaring constants',
									pos: stmt.pos.extend(end_pos)
								)
								continue
							}
							v_id, rt := c.comptime_expr_run(mut code_ast, value_expr,
								stmt.ident) or { return }
							val = v_id
							if hint.is_unknown() {
								hint = rt
							}
						}
						.if {
							c.facts.stats.comptime.if_expr--
							if_expr := code_ast.expr(value_expr.expr)
							if if_expr is ast.IfExpr {
								c.eval = ComptimeEval{}
								value_expr_id := c.comptime_if_expr(mut code_ast, if_expr) or {
									c.comptime_if_error(mut code_ast, stmt.pos)
									return
								}
								if value_expr_id != ast.c_nothing {
									resolved := code_ast.expr(value_expr_id)
									if resolved is ast.FnExpr && !resolved.is_method {
										rebind_anon_fn(mut code_ast, value_expr_id, resolved,
											stmt.ident, stmt.scope_id)
									}
									val = value_expr_id
								}
							}
						}
						.sizeof {
							val = c.comptime_expr_sizeof(mut code_ast, value_expr) or {
								return error('(${@FILE_LINE}) CompTimeExpr "${value_expr.ident}" failed: ${err.msg()}')
							}
						}
						.offsetof {
							val = c.comptime_expr_offsetof(mut code_ast, value_expr) or {
								return error('(${@FILE_LINE}) CompTimeExpr "${value_expr.ident}" failed: ${err.msg()}')
							}
						}
						.system_library {
							c.facts.stats.comptime.system_library_expr--
							c.register_ffi_lib_decl(code_ast, stmt, value_expr, .system) or {
								return error('(${@FILE_LINE}) ${err.msg()}')
							}
							continue
						}
						.library {
							c.facts.stats.comptime.library_expr--
							c.register_ffi_lib_decl(code_ast, stmt, value_expr, .user) or {
								return error('(${@FILE_LINE}) ${err.msg()}')
							}
							continue
						}
						else {
							return error('(${@FILE_LINE}) unexpected or unimplemented CompTimeExpr "${value_expr.ident}"')
						}
					}
				}

				code_ast.body << code_ast.make_stmt(ast.DeclStmt{
					...stmt
					value:     val
					type_hint: hint
				})
			}
			else {
				code_ast.body << stmt_id
			}
		}
	}
}

// transfer_scopes shares the scope tables of the merged modules and the builtin declarations with `to`.
fn (c &Cat) transfer_scopes(mut to Facts) {
	// the scope tables of the merged modules, `global` is shared object by object below
	for mod_alias, _ in c.facts.modules {
		for scope_id in c.facts.module_scopes[mod_alias] {
			if scope_id == w.c_global_ident {
				continue
			}
			if scope := c.facts.scopes[scope_id] {
				to.scopes[scope_id] = scope
				to.transferred[scope_id] = true
			}
		}
	}

	builtin_ast := c.facts.modules[w.c_builtin_ident] or { return }
	// The builtin fn and type declarations in `global`, so builtin fn/method bodies can still compile with the `to` facts
	for stmt_id in builtin_ast.body {
		stmt := builtin_ast.stmt(stmt_id)
		if stmt is ast.DeclStmt {
			value := builtin_ast.expr(stmt.value)
			if value is ast.FnExpr && !value.is_method {
				if def_scope := c.facts.scopes[value.scope_id] {
					if obj := def_scope.find(stmt.ident) {
						mut to_def := to.scope(ScopeKey.from_id(value.scope_id))
						to_def.insert(stmt.ident, obj) or {}
					}
				}
			}
		}
		type_ident := match stmt {
			ast.UnionOrStructDeclStmt { stmt.ident }
			ast.EnumDeclStmt { stmt.ident }
			ast.AliasDeclStmt { stmt.ident }
			else { '' }
		}
		if type_ident != '' {
			if def_scope := c.facts.scopes[w.c_global_ident] {
				if obj := def_scope.find(type_ident) {
					mut to_def := to.scope(ScopeKey.from_id(w.c_global_ident))
					to_def.insert(type_ident, obj) or {}
				}
			}
		}
	}
}

// comptime_import_cached uses a pre-parsed module AST+Facts instead of lexing+parsing.
fn (mut c Cat) comptime_import_cached(cached PreParsedFile, alias string, module_file string) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	if cached.err != '' {
		return error(cached.err)
	}
	if cached.errors.len > 0 {
		// reported by `comptime_import` in the module source
		c.import_errors << cached.errors
		return error(c_import_errors_reported)
	}

	mut facts := c.facts_for_module_import()
	_ = facts.register_input(w.Input{ source: module_file, type: .file })
	// ... also copy pre-parsed scope entries and stats
	for scope_id, scope in cached.facts.scopes {
		if mut existing := facts.scopes[scope_id] {
			existing.merge(scope) or {
				return error('(${@FILE_LINE}) merging cached scope "${scope_id}" for "${alias}" failed: ${err.msg()}')
			}
		} else {
			facts.scopes[scope_id] = scope
		}
	}
	facts.key = cached.facts.key
	facts.code.merge(cached.facts.code)
	facts.stats.add(cached.facts.stats)
	facts.solver.merge(cached.facts.solver) or {}

	for imported in cached.facts.all_imports {
		if imported !in facts.all_imports {
			facts.all_imports << imported
		}
	}

	facts.modules[alias] = ast.AST{} // placeholder

	mut module_ast := cached.ast
	module_ast.type = .module

	$if dump_ast ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} parsed module "${alias}" AST (pre-parsed):')
		module_ast.dump()
	}

	mut result := c.finalize_module_import(alias, module_ast, facts)!
	c.merge_module_import(mut result, module_file)!
}

// comptime_load_code_cached uses a pre-parsed file AST+Facts instead of lexing+parsing.
fn (mut c Cat) comptime_load_code_cached(mut code_ast ast.AST, cached PreParsedFile, code_file_path string) ![]ast.StmtId {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
	}
	if cached.err != '' {
		return error(cached.err)
	}
	if cached.errors.len > 0 {
		mut w_errors := ''
		for err_item in cached.errors {
			w_errors += errors.pretty(c.facts, err_item) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	_ = c.facts.register_input(w.Input{ source: code_file_path, type: .file })

	c.facts.merge(cached.facts) or {
		return error('(${@FILE_LINE}) error in `\$load` "${code_file_path}" while merging facts: ${err.msg()}')
	}

	$if dump_load ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} load file "${code_file_path}" AST (pre-parsed):')
		cached.ast.dump()
	}

	// TODO: shared with `lex_parse_and_merge`
	mut file_code_ast := cached.ast
	merged_body := code_ast.merge(&file_code_ast)

	mut result_stmts := []ast.StmtId{}
	for merged_stmt_id in merged_body {
		merged_stmt := code_ast.stmt(merged_stmt_id)
		if merged_stmt is ast.CompTimeStmt && merged_stmt.ident == .import {
			c.comptime_import(mut code_ast, merged_stmt) or {
				if err.msg() == c_import_errors_reported {
					return err
				}
				return error('(${@FILE_LINE}) `\$load` "${code_file_path}": ${err.msg()}')
			}
			continue
		}
		if merged_stmt is ast.DeclStmt {
			merged_value := code_ast.expr(merged_stmt.value)
			if merged_value is ast.CompTimeExpr {
				if merged_value.ident == .system_library {
					c.facts.stats.comptime.system_library_expr--
					c.register_ffi_lib_decl(code_ast, merged_stmt, merged_value, .system) or {
						return error('(${@FILE_LINE}) `\$load` "${code_file_path}": ${err.msg()}')
					}
					continue
				} else if merged_value.ident == .library {
					c.facts.stats.comptime.library_expr--
					c.register_ffi_lib_decl(code_ast, merged_stmt, merged_value, .user) or {
						return error('(${@FILE_LINE}) `\$load` "${code_file_path}": ${err.msg()}')
					}
					continue
				}
			}
		}
		result_stmts << merged_stmt_id
	}
	c.resolve_types_in(mut code_ast, result_stmts, ScopeKey.from_id(code_ast.scope_id),
		type_names_only: true
	) or { return error('(${@FILE_LINE}) `\$load` "${code_file_path}": ${err.msg()}') }
	return result_stmts
}

@[params]
struct LexParseMergeOpts {
	reset_key ScopeKey @[required]
	label     string   @[required] // used in e.g. error messages

	copy_facts      bool
	filter_comptime bool
}

// lex_parse_and_merge lexes + parses the W source in `input` and merges the resulting statements into `code_ast`.
// lex_parse_and_merge returns the merged statement ids.
// Used by: `$load`, `$code` and also, currently, the logic for `str()` methods.
fn (mut c Cat) lex_parse_and_merge(mut code_ast ast.AST, input w.Input, opts LexParseMergeOpts) ![]ast.StmtId {
	// NOTE: a fresh `Facts` is used instead of `c.facts` because the parser resets `facts.solver` (via `p.mode`),
	// which would drop loaded code from the solver, and parsing as a program can leave an `ErrorStmt` that panics
	// during bytecode compilation after the CAT finalize stage.
	wtrace := c.wtrace.bump_level()
	mut facts := Facts.new()
	defer { unsafe { facts.free_after_merge(c.facts) } }

	input_id := c.facts.register_input(input)
	facts.copy_inputs_from(c.facts) // so registered `input` is included in fresh facts
	if opts.copy_facts {
		facts.modules = c.facts.modules.clone()
		facts.env = c.facts.env
		facts.all_imports = c.facts.modules.keys()
		for scope_id, scope in c.facts.scopes {
			facts.scopes[scope_id] = scope
		}
	}
	input_u8 := input.to(.buffer_u8)!
	defer { unsafe { input_u8.free() } }

	$if dump_source ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} ${opts.label} source code:')
		input.dump()
	}

	mut l := lexer.make(
		wtrace:   wtrace
		input_id: input_id
		buffer:   input_u8.buffer_u8
	)
	mut tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		mut e := ''
		for it in l.errors {
			e += errors.pretty(c.facts, it) + '\n'
		}
		unsafe { tokens.free() }
		return error('(${@FILE_LINE}) ${opts.label}: ${e.trim('\n')}')
	}

	mut p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		buffer:    l.buffer
		facts:     facts
		reset_key: opts.reset_key
	)
	defer { unsafe { p.free() } }
	mut gen_ast := p.parse()!
	defer { unsafe { gen_ast.free_deep() } }
	if p.errors.len > 0 {
		mut e := ''
		for it in p.errors {
			e += errors.pretty(c.facts, it) + '\n'
		}
		return error('(${@FILE_LINE}) ${opts.label}: ${e.trim('\n')}')
	}

	c.facts.merge(facts) or {
		return error('(${@FILE_LINE}) ${opts.label}: merging facts failed: ${err.msg()}')
	}

	$if dump_load ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} ${opts.label} AST:')
		gen_ast.dump()
	}

	// TODO: shared with `comptime_load_code_cached`
	merged_body := code_ast.merge(&gen_ast)
	defer { unsafe { merged_body.free() } }
	mut result := []ast.StmtId{}
	for sid in merged_body {
		if opts.filter_comptime {
			merged_stmt := code_ast.stmt(sid)
			if merged_stmt is ast.CompTimeStmt && merged_stmt.ident == .import {
				c.comptime_import(mut code_ast, merged_stmt) or {
					if err.msg() == c_import_errors_reported {
						return err
					}
					return error('(${@FILE_LINE}) ${opts.label}: ${err.msg()}')
				}
				continue
			}
			if merged_stmt is ast.DeclStmt {
				merged_value := code_ast.expr(merged_stmt.value)
				if merged_value is ast.CompTimeExpr {
					if merged_value.ident == .system_library {
						c.facts.stats.comptime.system_library_expr--
						c.register_ffi_lib_decl(code_ast, merged_stmt, merged_value, .system) or {
							return error('(${@FILE_LINE}) ${opts.label}: ${err.msg()}')
						}
						continue
					} else if merged_value.ident == .library {
						c.facts.stats.comptime.library_expr--
						c.register_ffi_lib_decl(code_ast, merged_stmt, merged_value, .user) or {
							return error('(${@FILE_LINE}) ${opts.label}: ${err.msg()}')
						}
						continue
					}
				}
			}
		}
		result << sid
	}
	c.resolve_types_in(mut code_ast, result, ScopeKey.from_id(code_ast.scope_id),
		type_names_only: true
	) or { return error('(${@FILE_LINE}) ${opts.label}: ${err.msg()}') }
	return result
}

// inject_import merges an `$import <module_ident>` into `code_ast` and processes it.
fn (mut c Cat) inject_import(mut code_ast ast.AST, module_ident string) {
	ids := c.lex_parse_and_merge(mut code_ast, w.Input{
		source: '\$import ${module_ident}'
		type:   .code
	},
		reset_key:  ScopeKey.from_id(code_ast.scope_id)
		label:      '<auto-generated ${module_ident} import>'
		copy_facts: true
	) or {
		c.error_type(mut code_ast, '(${@FILE_LINE}) auto `\$import ${module_ident}` failed: ${err.msg()}',
			pos: w.Pos{}
		)
		return
	}
	for sid in ids {
		stmt := code_ast.stmt(sid)
		if stmt is ast.CompTimeStmt && stmt.ident == .import {
			ct := stmt as ast.CompTimeStmt
			mut import_stmt := code_ast.stmt(ct.stmt) as ast.ImportStmt
			// NOTE: mark as referenced. Caller is expected to only import if something *actually* need the import...
			import_stmt.is_referenced = true
			code_ast.set_stmt(ct.stmt, import_stmt)
			c.comptime_import(mut code_ast, ct) or {
				if err.msg() != c_import_errors_reported {
					c.error_type(mut code_ast, '(${@FILE_LINE}) auto `\$import ${module_ident}` failed: ${err.msg()}',
						pos: w.Pos{}
					)
				}
			}
			code_ast.delete_stmt(sid)
		}
	}
}

// run_ast_fn_return_type returns the declared return type of the top level function `ident`.
fn run_ast_fn_return_type(code_ast &ast.AST, ident string) ?types.Type {
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt is ast.DeclStmt && stmt.ident == ident {
			value := code_ast.expr(stmt.value)
			if value is ast.FnExpr {
				return value.return_type.get()
			}
		}
	}
	return none
}

// comptime_finalize_module finalizes an imported module's AST.
fn (mut c Cat) comptime_finalize_module(mut module_ast ast.AST, facts &Facts) ! {
	c.push_comptime_state()
	defer {
		c.pop_comptime_state()
	}
	c.facts = unsafe { facts }

	// NOTE: `c.pop_comptime_state()` must run on every return between here and the intended pop below.
	c.finalize(mut module_ast, FinalizeConfig{
		stages: .prepare | .comptime | .resolve_types | .option_result | .checker
	}) or {
		if !module_ast.has_errors() {
			return err
		}
	}
	if module_ast.has_errors() {
		// reported by `comptime_import` in the module source
		c.import_errors << module_ast.errors
		return error(c_import_errors_reported)
	}

	// TODO: should rewrite stages be controllable like the major stages?
	// Rewrite enum value shorthand (.field -> Type.field) without running the
	// full rewrite stage (... | .rewrite) which filters unused functions.
	c.rewrite_enum_value_exprs(mut module_ast)
	c.check_enum_field_accesses(mut module_ast)
	if module_ast.has_errors() {
		c.import_errors << module_ast.errors
		return error(c_import_errors_reported)
	}
}

const c_import_errors_reported = 'module errors are reported in module'

// comptime_import handles a single `$import` statement: loads and finalizes the module,
// an `$import` only mutates internal data structures so does not return any "new" AST nodes.
// comptime_import imports the module `stmt` names, see `comptime_import_module`.
fn (mut c Cat) comptime_import(mut code_ast ast.AST, stmt ast.CompTimeStmt) ! {
	c.comptime_import_module(mut code_ast, stmt) or {
		if c.import_errors.len == 0 {
			return err
		}
		import_stmt := code_ast.stmt(stmt.stmt) as ast.ImportStmt
		note := 'the module is imported by `\$import \'${import_stmt.path}\'` at ${c.pos_file_line_col(stmt.pos)}'
		for module_err in c.import_errors {
			code_ast.errors << w.WError{
				...module_err
				details: w.Details{
					text: if module_err.details.text == '' {
						note
					} else {
						'${module_err.details.text}\n${note}'
					}
				}
			}
		}
		c.import_errors.clear()
		return error(c_import_errors_reported)
	}
}

// pos_file_line_col returns `<file>:<line>:<col>` of `pos`.
fn (c &Cat) pos_file_line_col(pos w.Pos) string {
	file := if input := c.facts.get_input(pos.input_id) {
		if input.type == .file { os.file_name(input.source) } else { '<memory>' }
	} else {
		'<memory>'
	}
	return '${file}:${pos.line}:${pos.col}'
}

fn (mut c Cat) comptime_import_module(mut code_ast ast.AST, stmt ast.CompTimeStmt) ! {
	c.facts.stats.comptime.import_stmt--
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert stmt.ident == .import
	import_stmt := code_ast.stmt(stmt.stmt) as ast.ImportStmt
	alias := import_stmt.alias

	// `is_referenced` is registered by the parser when `alias` is referenced in the file that also declared the import
	if !import_stmt.is_referenced && alias != w.c_builtin_ident {
		code_ast.error('unused import "${import_stmt.path}"', pos: import_stmt.pos)
		return
	}
	// ... so only imports that survive comptime (`$if`) resolution should reach this point

	// already handled
	if alias == w.c_builtin_ident && alias in c.facts.modules {
		return
	}

	// Resolve the module file path
	source_file := if input := c.facts.get_input(stmt.pos.input_id) {
		if input.type == .file { input.source } else { '' }
	} else {
		''
	}
	module_file := resolve_import_path(import_stmt, source_file) or {
		return error('(${@FILE_LINE}) could not resolve path for \$import "${alias}"')
	}

	mod_key := c.module_key_for_file(module_file, alias)
	if alias != w.c_builtin_ident {
		c.facts.add_module_alias(ScopeKey.from_id(stmt.scope_id).module_id(), alias, mod_key)
		if mod_key !in c.facts.all_imports {
			c.facts.all_imports << mod_key
		}
	}

	// Detect cyclic $import using the module dependency graph.
	// 'builtin' is excluded: include_builtin injects $import builtin into every module,
	// so sub-modules of builtin (e.g. mem) will always reference it - not a user cycle.
	if mod_key != w.c_builtin_ident {
		c.mi_add_module_import_deps(c.facts.key.module_id(), '${w.c_global_ident}.${mod_key}')
		c.module_solver.reset_traversal()
		c.module_solver.resolve() or {
			return error('(${@FILE_LINE}) cyclic \$import: ${err.msg()}')
		}
	}
	if mod_key in c.facts.modules {
		return
	}

	// Check pre-parse cache
	if cached := c.pre_parsed[module_file] {
		$if trace_facts ? {
			eprintln('${c.wtrace.indent('>')} cat ${@FN} using pre-parsed cached file for "${mod_key}" from entry point "${module_file}" ...')
		}
		c.comptime_import_cached(cached, mod_key, module_file)!
		return
	}

	// Fallback: lex + parse (not in pre-parse cache)
	mut result := c.module_import(mod_key, module_file)!
	c.merge_module_import(mut result, module_file)!
}

fn (mut c Cat) module_key_for_file(module_file string, alias string) string {
	if mod_key := c.module_keys[module_file] {
		return mod_key
	}
	mut mod_key := alias
	for n := 2; mod_key in c.module_files; n++ {
		mod_key = '${alias}_${n}'
	}
	c.module_keys[module_file] = mod_key
	c.module_files[mod_key] = module_file
	return mod_key
}

// module_import returns the result of lexing, parsing and finalizing of module `alias` in `module_file`.
fn (mut c Cat) module_import(alias string, module_file string) !&ModuleImportResult {
	wtrace := c.wtrace.bump_level()
	input := w.Input{
		source: module_file
		type:   .file
	}
	mut facts := c.facts_for_module_import()
	input_id := facts.register_input(input)
	defer {
		if facts != unsafe { nil } {
			c.facts.copy_inputs_from(facts)
			unsafe { free(facts) }
		}
	}
	input_u8 := input.to(.buffer_u8)!

	$if dump_source ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} compile module "${alias}" source code:')
		input.dump()
	}

	$if trace_facts ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} importing "${alias}" from entry point "${module_file}"')
	}

	mut l := lexer.make(
		wtrace:   wtrace
		input_id: input_id
		buffer:   input_u8.buffer_u8
	)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		// reported by `comptime_import` in the module source
		c.import_errors << l.errors
		return error(c_import_errors_reported)
	}

	facts.module_key(alias)
	if alias == w.c_builtin_ident {
		// pop so the facts.key becomes just `global` (builtin types is stored in global)
		facts.key.pop()
	}

	// Register a placeholder before finalization to break cyclic imports.
	// Without this, a module imported by builtin (e.g. mem) gets $import builtin
	// injected by include_builtin, which would re-enter comptime_import("builtin")
	// before builtin's own entry is registered - causing infinite recursion.
	facts.modules[alias] = ast.AST{}

	mut p := parser.make(
		wtrace:    wtrace
		tokens:    tokens
		buffer:    l.buffer
		facts:     facts
		reset_key: facts.key
	)

	mut module_ast := p.parse()!
	module_ast.type = .module
	$if dump_ast ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} parsed module "${alias}" AST:')
		module_ast.dump()
	}
	if p.errors.len > 0 {
		// reported by `comptime_import` in the module source
		c.import_errors << p.errors
		return error(c_import_errors_reported)
	}
	finalize_facts := facts
	facts = unsafe { nil } // `finalize_module_import` frees it
	result := c.finalize_module_import(alias, module_ast, finalize_facts)!
	$if dump_module ? {
		eprintln('${c.wtrace.indent('>')} cat ${@FN} final module "${alias}" AST:')
		result.ast.dump()
	}
	return result
}

// move_block_body relocates `block`'s stmts into the scope at `to_scope_id`.
fn (mut c Cat) move_block_body(mut code_ast ast.AST, block ast.BlockStmt, to_scope_id string) ! {
	if block.scope_id == '' {
		panic('(${@FILE_LINE}) ${@FN}: block has empty scope_id')
	}
	if block.scope_id == to_scope_id {
		panic('(${@FILE_LINE}) ${@FN}: can not move block into to itself')
	}
	mut from_scope := c.facts.scopes[block.scope_id] or { return }
	mut to_scope := c.facts.scope(ScopeKey.from_id(to_scope_id))
	for stmt_id in block.body {
		stmt := code_ast.stmt(stmt_id)
		match stmt {
			ast.DeclStmt {
				value := code_ast.expr(stmt.value)
				if obj := from_scope.find(stmt.ident) {
					moved_obj := if value is ast.FnExpr && !value.is_method {
						types.Object(types.Type(value.type()))
					} else {
						obj
					}
					c.move_scope_entry(mut from_scope, mut to_scope, stmt.ident, moved_obj)!
				}
				code_ast.set_stmt(stmt_id, ast.DeclStmt{
					...stmt
					scope_id: to_scope_id
				})
				if value is ast.FnExpr {
					moved := ast.FnExpr{
						...value
						scope_id: to_scope_id
					}
					code_ast.set_expr(stmt.value, moved)
					// the body sees the params in the moved fn's scope
					c.bake_subst_stmt(mut code_ast, value.body, map[string]types.Type{},
						value.scope_id(), moved.scope_id())
				}
			}
			ast.UnionOrStructDeclStmt {
				if obj := from_scope.find(stmt.ident) {
					c.move_scope_entry(mut from_scope, mut to_scope, stmt.ident, obj)!
				}
				code_ast.set_stmt(stmt_id, ast.UnionOrStructDeclStmt{
					...stmt
					scope_id: to_scope_id
				})
			}
			ast.EnumDeclStmt {
				if obj := from_scope.find(stmt.ident) {
					c.move_scope_entry(mut from_scope, mut to_scope, stmt.ident, obj)!
				}
				code_ast.set_stmt(stmt_id, ast.EnumDeclStmt{
					...stmt
					scope_id: to_scope_id
				})
			}
			ast.AliasDeclStmt {
				if obj := from_scope.find(stmt.ident) {
					c.move_scope_entry(mut from_scope, mut to_scope, stmt.ident, obj)!
				}
				code_ast.set_stmt(stmt_id, ast.AliasDeclStmt{
					...stmt
					scope_id: to_scope_id
				})
			}
			ast.CompTimeStmt {
				code_ast.set_stmt(stmt_id, ast.CompTimeStmt{
					...stmt
					scope_id: to_scope_id
				})
			}
			else {}
		}
	}
}

fn (c &Cat) move_scope_entry(mut from Scope, mut to Scope, ident string, obj types.Object) ! {
	to.insert(ident, obj) or {
		return error('(${@FILE_LINE}) moved decl "${ident}" conflicts with existing entry in destination scope "${to.name}": ${err.msg()}')
	}
	from.objects.delete(ident)
}

// comptime_delete_stmt deletes `id` (incl. children)
fn (mut c Cat) comptime_delete_stmt(mut code_ast ast.AST, id ast.StmtId) {
	if id == ast.c_nothing {
		return
	}
	c.facts.stats.minus(stats(&code_ast, ast.Node(id)))
	code_ast.delete_stmt(id)
}

// comptime_delete_expr deletes `id` (incl. children).
fn (mut c Cat) comptime_delete_expr(mut code_ast ast.AST, id ast.ExprId) {
	if id == ast.c_nothing {
		return
	}
	c.facts.stats.minus(stats(&code_ast, ast.Node(id)))
	code_ast.delete_expr(id)
}

// comptime_if evaluates compile time `$if` condition `stmt` and returns AST elements of the body of the evaluation.
// comptime_if returns `none` if `stmt` condition can not be evaluated.
fn (mut c Cat) comptime_if(mut code_ast ast.AST, stmt ast.CompTimeStmt) ?[]ast.StmtId {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert stmt.ident == .if
	expr_stmt := (code_ast.stmt(stmt.stmt) as ast.ExprStmt)
	if_stmt := (code_ast.expr(expr_stmt.expr) as ast.IfExpr)

	bc_value := c.comptime_if_eval_condition(mut code_ast, if_stmt.cond)?
	c.comptime_delete_expr(mut code_ast, if_stmt.cond)

	mut picked := ast.BlockStmt{
		scope_id: '${w.c_unused_scope_id} (comptime_if)'
	}
	if bc_value {
		picked = code_ast.stmt(if_stmt.body) as ast.BlockStmt
		for ei in if_stmt.elseif {
			c.comptime_delete_expr(mut code_ast, ei.cond)
			c.comptime_delete_stmt(mut code_ast, ei.body)
		}
		c.comptime_delete_stmt(mut code_ast, if_stmt.else)
	} else {
		c.comptime_delete_stmt(mut code_ast, if_stmt.body)

		// try $else $if branches
		mut found := false
		for i, ei in if_stmt.elseif {
			ei_value := c.comptime_if_eval_condition(mut code_ast, ei.cond)?
			c.comptime_delete_expr(mut code_ast, ei.cond)
			if ei_value {
				picked = code_ast.stmt(ei.body) as ast.BlockStmt
				for j := i + 1; j < if_stmt.elseif.len; j++ {
					c.comptime_delete_expr(mut code_ast, if_stmt.elseif[j].cond)
					c.comptime_delete_stmt(mut code_ast, if_stmt.elseif[j].body)
				}
				c.comptime_delete_stmt(mut code_ast, if_stmt.else)
				found = true
				break
			} else {
				c.comptime_delete_stmt(mut code_ast, ei.body)
			}
		}

		// $else branch
		if !found && if_stmt.else != ast.c_nothing {
			picked = code_ast.stmt(if_stmt.else) as ast.BlockStmt
		}
	}
	if picked.scope_id == '' {
		// No body remaining can happen for bodies with only comptime statement(s) e.g.:
		// ```w
		// debug :: true
		// $if debug {
		//    $println('debug mode is on')
		// }
		// ```
		return []
	}
	c.move_block_body(mut code_ast, picked, stmt.scope_id) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: stmt.pos)
		return none
	}
	return picked.body
}

// rebind_anon_fn rewrites an anonymous function `FnExpr`
fn rebind_anon_fn(mut code_ast ast.AST, expr_id ast.ExprId, fn_expr ast.FnExpr, decl_ident string, decl_scope_id string) {
	assert fn_expr.is_anonymous, '(${@FILE_LINE}) rebind_anon_fn called on non-anonymous fn `${fn_expr.ident}`'
	code_ast.set_expr(expr_id, ast.FnExpr{
		...fn_expr
		ident:    decl_ident
		scope_id: decl_scope_id
	})
}

// comptime_block_prepare_eval returns the value expression at the end of `stmt_id` (expected to be an ast.BlockStmt).
// Other statements (everything before the end/tail statement) are pushed onto `c.eval.body` to be prepare for
// execution of the block itself.
fn (mut c Cat) comptime_block_prepare_eval(mut code_ast ast.AST, stmt_id ast.StmtId) ?ast.ExprId {
	if stmt_id == ast.c_nothing {
		panic('(${@FILE_LINE}) expected an ast.BlockStmt as `stmt_id` argument')
	}
	stmt := code_ast.stmt(stmt_id)
	if stmt !is ast.BlockStmt {
		panic('(${@FILE_LINE}) expected an ast.BlockStmt as `stmt_id` argument')
	}
	block := stmt as ast.BlockStmt
	if block.body.len == 0 {
		return ast.c_nothing
	}
	body_head := block.body[..block.body.len - 1]
	saved_len := c.eval.body.len
	c.eval.body << body_head
	defer {
		c.eval.body = c.eval.body[..saved_len]
	}

	last := code_ast.stmt(block.body.last())
	if last is ast.ExprStmt {
		if c.eval.body.len == 0 {
			return last.expr
		}
		return c.comptime_eval_block_to_literal(mut code_ast, last.expr)
	}
	if last is ast.DeclStmt {
		value := code_ast.expr(last.value)
		if value is ast.FnExpr {
			// Anonymous fn at branch tail, used for `func :: $if <expr> { <block> + fn() {} } $else { ... fn() {} }`
			return last.value
		}
	}
	// Nested `$if` *statement* at end/tail is a body's "value" expression.
	if inner_if := unwrap_if_stmt_as_expr(&code_ast, last) {
		c.facts.stats.comptime.if_stmt--
		return c.comptime_if_expr(mut code_ast, inner_if)
	}
	return ast.c_nothing
}

// unwrap_if_stmt_as_expr returns the `IfExpr` of a `$if` statement so it can be used
// where an expression is expected (i.e. as the tail of a `$if` expression)
// branch). Returns `none` if `stmt` isn't a `$if` statement.
fn unwrap_if_stmt_as_expr(code_ast &ast.AST, stmt ast.Stmt) ?ast.IfExpr {
	if stmt !is ast.CompTimeStmt {
		panic('(${@FILE_LINE}) expected an ast.CompTimeStmt as `stmt` argument')
	}
	cs := stmt as ast.CompTimeStmt
	if cs.ident != .if {
		panic('(${@FILE_LINE}) expected an ast.CompTimeStmt `.if` as `stmt` argument')
	}
	inner := code_ast.stmt(cs.stmt)
	if inner !is ast.ExprStmt {
		panic('(${@FILE_LINE}) malformed ast.CompTimeStmt `.if`')
	}
	inner_expr := code_ast.expr((inner as ast.ExprStmt).expr)
	if inner_expr !is ast.IfExpr {
		panic('(${@FILE_LINE}) malformed inner ast.CompTimeStmt `.if`')
	}
	return inner_expr as ast.IfExpr
}

// comptime_if_expr evaluates `x :: $if { ... } $else { ... }` and returns the result `ExprId`.
// comptime_if_expr returns `ast.c_nothing` if no branch result could be achieved.
// comptime_if_expr also collects branch body statements via `comptime_block_prepare_eval` to prepare for execution of the branch bodies.
fn (mut c Cat) comptime_if_expr(mut code_ast ast.AST, if_expr ast.IfExpr) ?ast.ExprId {
	bc_value := c.comptime_if_eval_condition(mut code_ast, if_expr.cond)?
	c.comptime_delete_expr(mut code_ast, if_expr.cond)
	if bc_value {
		for ei in if_expr.elseif {
			c.comptime_delete_expr(mut code_ast, ei.cond)
			c.comptime_delete_stmt(mut code_ast, ei.body)
		}
		c.comptime_delete_stmt(mut code_ast, if_expr.else)
		return c.comptime_block_prepare_eval(mut code_ast, if_expr.body)
	}
	c.comptime_delete_stmt(mut code_ast, if_expr.body)
	for i, ei in if_expr.elseif {
		ei_value := c.comptime_if_eval_condition(mut code_ast, ei.cond)?
		c.comptime_delete_expr(mut code_ast, ei.cond)
		if ei_value {
			for j := i + 1; j < if_expr.elseif.len; j++ {
				c.comptime_delete_expr(mut code_ast, if_expr.elseif[j].cond)
				c.comptime_delete_stmt(mut code_ast, if_expr.elseif[j].body)
			}
			c.comptime_delete_stmt(mut code_ast, if_expr.else)
			return c.comptime_block_prepare_eval(mut code_ast, ei.body)
		}
		c.comptime_delete_stmt(mut code_ast, ei.body)
	}
	return c.comptime_block_prepare_eval(mut code_ast, if_expr.else)
}

// comptime_const_expr converts all `CompTimeConstExpr` nodes (`@namespace.ident`) to their literal values.
// NOTE: comptime_const_expr should be run before any other comptime processing so that converted literal values
// are available everywhere in places like top-level `$if` conditions, constants, `$println` args, etc.
fn (mut c Cat) comptime_const_expr(mut code_ast ast.AST) ! {
	// OPTIMIZE: idea: all these expression array walks could be parallelized?
	for i, e in code_ast.exprs {
		if e is ast.CompTimeConstExpr {
			c.facts.stats.comptime.const_expr--
			code_ast.exprs[i] = c.comptime_const_expr_at(mut code_ast, e) or { return }
			if c.facts.stats.comptime.const_expr == 0 {
				break
			}
		}
	}
}

// comptime_const_expr_range resolves the `@namespace.ident` constants of the pool expressions `first..`
fn (mut c Cat) comptime_const_expr_range(mut code_ast ast.AST, first int) {
	for i := first; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		if e is ast.CompTimeConstExpr {
			c.facts.stats.comptime.const_expr--
			code_ast.exprs[i] = c.comptime_const_expr_at(mut code_ast, e) or { continue }
		}
	}
}

// comptime_const_expr_at resolves a `@namespace.ident` compile time constant to its literal expression.
// comptime_const_expr_at returns `none` for `@unknown` (and writes an AST error).
fn (mut c Cat) comptime_const_expr_at(mut code_ast ast.AST, e ast.CompTimeConstExpr) ?ast.Expr {
	facts := c.facts
	// TODO: make all these namespace string values consts in w.v ...
	lit := match e.namespace {
		'os' {
			mut is_true := false
			if target_os := c.env.define(w.c_target_os_define) {
				is_true = e.ident == target_os
			} else {
				$if linux {
					is_true = e.ident == w.c_os_linux
				} $else $if windows {
					is_true = e.ident == w.c_os_windows
				} $else $if macos {
					is_true = e.ident == w.c_os_macos
				} $else $if freebsd {
					is_true = e.ident == w.c_os_freebsd
				} $else $if openbsd {
					is_true = e.ident == w.c_os_openbsd
				} $else $if android {
					is_true = e.ident == w.c_os_android
				} $else {
					is_true = e.ident == 'unknown'
				}
			}
			ast.Expr(ast.BasicLitExpr{
				pos:   e.pos
				kind:  .bool
				value: if is_true { 'true' } else { 'false' }
			})
		}
		'arch' {
			mut is_true := false
			if c.env.target_os() == w.c_os_wasm32_emcc {
				is_true = e.ident == 'wasm32'
			} else if target_arch := c.env.define(w.c_target_arch_define) {
				is_true = e.ident == target_arch
			} else {
				$if amd64 {
					is_true = e.ident == w.c_arch_amd64
				} $else $if arm64 {
					is_true = e.ident == w.c_arch_arm64
				} $else $if arm32 {
					is_true = e.ident == w.c_arch_arm32
				} $else $if i386 {
					is_true = e.ident == w.c_arch_i386
				} $else {
					is_true = e.ident == 'unknown'
				}
			}

			ast.Expr(ast.BasicLitExpr{
				pos:   e.pos
				kind:  .bool
				value: if is_true { 'true' } else { 'false' }
			})
		}
		'backend' {
			is_true := match c.env.backend {
				.vm { e.ident == 'vm' }
				.c { e.ident == 'c' }
			}
			ast.Expr(ast.BasicLitExpr{
				pos:   e.pos
				kind:  .bool
				value: if is_true { 'true' } else { 'false' }
			})
		}
		'build' {
			match e.ident {
				'prod' {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .bool
						value: if c.env.prod { 'true' } else { 'false' }
					})
				}
				else {
					code_ast.error('unknown `@build` constant "${e.ident}"', pos: e.pos)
					return none
				}
			}
		}
		'code' {
			match e.ident {
				'line' {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .integer
						value: '${e.pos.line}'
					})
				}
				'column' {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .integer
						value: '${e.pos.col}'
					})
				}
				'file_abs' {
					file := if input := facts.get_input(e.pos.input_id) {
						if input.type == .file { os.real_path(input.source) } else { '<memory>' }
					} else {
						'<unknown>'
					}
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .string
						value: file
					})
				}
				'file' {
					file_name := if input := facts.get_input(e.pos.input_id) {
						if input.type == .file { os.file_name(input.source) } else { '<memory>' }
					} else {
						'<unknown>'
					}
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .string
						value: file_name
					})
				}
				'root' {
					// `@code.root` is the absolute directory of the "main" input file
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .string
						value: facts.code_root()
					})
				}
				'dir' {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .string
						value: facts.code_dir(e.pos.input_id)
					})
				}
				else {
					code_ast.error('unknown `@code` constant "${e.ident}"', pos: e.pos)
					return none
				}
			}
		}
		'd' {
			if val := c.env.define(e.ident) {
				if val == 'true' || val == 'false' {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .bool
						value: val
					})
				} else if _ := strconv.parse_int(val, 10, 64) {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .integer
						value: val
					})
				} else if _ := strconv.atof64(val) {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .float
						value: val
					})
				} else {
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .string
						value: val
					})
				}
			} else {
				// TODO: make this not rely on ErrorExpr...
				ast.Expr(ast.ErrorExpr{
					pos:   e.pos
					value: w.WError{
						area:   .ast
						origin: c_missing_define_error_origin
						text:   'undefined compile-time define `@d.${e.ident}` (pass `-d ${e.ident}` or `-d ${e.ident}=value`)'
					}
				})
			}
		}
		'w' {
			match e.ident {
				'modules' {
					root := modules_root() or {
						code_ast.error('`@w.modules` found no `${w.c_builtin_ident}` module',
							pos: e.pos
						)
						return none
					}
					ast.Expr(ast.BasicLitExpr{
						pos:   e.pos
						kind:  .string
						value: root
					})
				}
				else {
					code_ast.error('unknown `@w` constant "${e.ident}"', pos: e.pos)
					return none
				}
			}
		}
		else {
			code_ast.error('unknown compile-time constant namespace `@${e.namespace}`',
				pos: e.pos
			)
			return none
		}
	}
	return lit
}

// modules_root returns the absolute directory of the modules `$import builtin` resolves to (used for `@w.modules`).
fn modules_root() ?string {
	builtin_file := resolve_import_path_from_segments([w.c_builtin_ident])?
	return os.dir(os.dir(builtin_file))
}

// comptime_resolve_const_expr_at resolves `@os.*`/`@arch.*`/`@d.*`/`@code.*` to literals.
// comptime_resolve_const_expr_at also resolves literal composed (sub-)expressions (`==`, `<`, `&&`/`||`, `!`, ((x<y) || (x<=y)), etc.).
// in place. A comparison of incompatible literal kinds is a compile error.
fn (mut c Cat) comptime_resolve_const_expr_at(mut code_ast ast.AST, expr_id ast.ExprId) ! {
	if expr_id == ast.c_nothing {
		return
	}
	expr := code_ast.expr(expr_id)
	match expr {
		ast.CompTimeConstExpr {
			if lit := c.comptime_const_expr_at(mut code_ast, expr) {
				c.facts.stats.comptime.const_expr--
				code_ast.set_expr(expr_id, lit)
			}
			// TODO: make this not rely on ErrorExpr...
			c.comptime_rewrite_missing_define_at(mut code_ast, expr_id)
		}
		ast.ErrorExpr {
			c.comptime_rewrite_missing_define_at(mut code_ast, expr_id)
		}
		ast.PrefixExpr {
			c.comptime_resolve_const_expr_at(mut code_ast, expr.right)!
			right := code_ast.expr(expr.right)
			if expr.operator.kind == .not && right is ast.BasicLitExpr {
				if right.kind != .bool {
					return error('(${@FILE_LINE}) `!` in a `\$if` condition needs a `bool`, not a ${right.kind} (`${right.value}`)')
				}
				code_ast.set_expr(expr_id, ast.BasicLitExpr{
					pos:   expr.pos
					kind:  .bool
					value: if right.value == 'true' { 'false' } else { 'true' }
				})
			}
		}
		ast.InfixExpr {
			c.comptime_resolve_const_expr_at(mut code_ast, expr.left)!
			c.comptime_resolve_const_expr_at(mut code_ast, expr.right)!
			left := code_ast.expr(expr.left)
			right := code_ast.expr(expr.right)
			if left is ast.BasicLitExpr && right is ast.BasicLitExpr {
				res := comptime_eval_lit_infix(left, expr.operator, right)!
				if res.ok {
					code_ast.set_expr(expr_id, ast.BasicLitExpr{
						pos:   expr.pos
						kind:  res.lit.kind
						value: res.lit.value
					})
				}
			}
		}
		ast.GroupExpr {
			c.comptime_resolve_const_expr_at(mut code_ast, expr.expr)!
			inner := code_ast.expr(expr.expr)
			if inner is ast.BasicLitExpr {
				code_ast.set_expr(expr_id, ast.BasicLitExpr{
					pos:   expr.pos
					kind:  inner.kind
					value: inner.value
				})
			}
		}
		else {}
	}
}

// LitEval is the result of `comptime_eval_lit_infix`: `lit` if `ok`.
struct LitEval {
	ok  bool
	lit ast.BasicLitExpr
}

// comptime_eval_lit_infix returns the evaluation result `LitEval` of `left <op> right` of two literals.
// Operations left to the runtime (e.g. arithmetic) is `!LitEval.ok`.
fn comptime_eval_lit_infix(left ast.BasicLitExpr, op token.Token, right ast.BasicLitExpr) !LitEval {
	if op.kind !in [.and, .or, .eq, .ne, .lt, .le, .gt, .ge] {
		return LitEval{}
	}
	if op.kind in [.and, .or] {
		if left.kind != .bool || right.kind != .bool {
			return error('(${@FILE_LINE}) `${op.lexeme}` in a `\$if` condition needs `bool` operands, got a ${left.kind} (`${left.value}`) and a ${right.kind} (`${right.value}`)')
		}
		lb := left.value == 'true'
		rb := right.value == 'true'
		res := (op.kind == .and && lb && rb) || (op.kind == .or && (lb || rb))
		return comptime_bool_lit(left.pos, res)
	}
	numeric := left.kind in [.integer, .float] && right.kind in [.integer, .float]
	if !numeric && left.kind != right.kind {
		return error(
			'(${@FILE_LINE}) a `\$if` condition can not compare a ${left.kind} (`${left.value}`) to a ${right.kind} (`${right.value}`).' +
			' NOTE: a missing `-d` define evaluates to `false`. A define may be unset. Check `\$if @d.<define> { ... }`')
	}
	if numeric {
		// leave radix prefixed and `_` separated literals to the runtime
		for lit in [left, right] {
			if lit.value.contains('_') || lit.value.starts_with('0x') || lit.value.starts_with('0b')
				|| lit.value.starts_with('0o') {
				return LitEval{}
			}
		}
		mut res := false
		if left.kind == .float || right.kind == .float {
			l := left.value.f64()
			r := right.value.f64()
			res = match op.kind {
				.eq { l == r }
				.ne { l != r }
				.lt { l < r }
				.le { l <= r }
				.gt { l > r }
				.ge { l >= r }
				else { panic('(${@FILE_LINE}) unexpected comparison operator `${op.lexeme}`') }
			}
		} else {
			l := left.value.i64()
			r := right.value.i64()
			res = match op.kind {
				.eq { l == r }
				.ne { l != r }
				.lt { l < r }
				.le { l <= r }
				.gt { l > r }
				.ge { l >= r }
				else { panic('(${@FILE_LINE}) unexpected comparison operator `${op.lexeme}`') }
			}
		}
		return comptime_bool_lit(left.pos, res)
	}
	if left.kind == .string && op.kind in [.lt, .le, .gt, .ge] {
		res := match op.kind {
			.lt { left.value < right.value }
			.le { left.value <= right.value }
			.gt { left.value > right.value }
			else { left.value >= right.value }
		}
		return comptime_bool_lit(left.pos, res)
	}
	if op.kind !in [.eq, .ne] {
		return error('(${@FILE_LINE}) ${left.kind}s (`${left.value}`, `${right.value}`) can not be compared using `${op.lexeme}` in a `\$if` condition')
	}
	res := if op.kind == .eq { left.value == right.value } else { left.value != right.value }
	return comptime_bool_lit(left.pos, res)
}

// comptime_bool_lit returns a `bool` literal of `value` at `pos`.
fn comptime_bool_lit(pos w.Pos, value bool) LitEval {
	return LitEval{
		ok:  true
		lit: ast.BasicLitExpr{
			pos:   pos
			kind:  .bool
			value: if value { 'true' } else { 'false' }
		}
	}
}

// comptime_rewrite_missing_define_at rewrites a missing `@d.*` define `ErrorExpr` at `expr_id`.
// FIXME: A missing `@d.*` define currently relies on a hack `ErrorExpr` that gets turned into `false`...
fn (mut c Cat) comptime_rewrite_missing_define_at(mut code_ast ast.AST, expr_id ast.ExprId) {
	resolved := code_ast.expr(expr_id)
	if resolved is ast.ErrorExpr && resolved.value.origin == c_missing_define_error_origin {
		code_ast.set_expr(expr_id, ast.BasicLitExpr{
			pos:   resolved.pos
			kind:  .bool
			value: 'false'
		})
	}
}

// TODO: is reporting this a waste of CPU cycles?
fn (mut c Cat) check_missing_defines(mut code_ast ast.AST) {
	for e in code_ast.exprs {
		if e is ast.ErrorExpr && e.value.origin == c_missing_define_error_origin {
			code_ast.errors << w.make_error(.cat, e.value.text, pos: e.pos)
		}
	}
}

// comptime_if_eval_condition evaluates a compile-time `$if` expression's condition and returns the (boolean) result.
// comptime_if_eval_condition use `c.eval.body` for any "local" stmts that should be prepended to the final list of statements executed.
fn (mut c Cat) comptime_if_eval_condition(mut code_ast ast.AST, cond ast.ExprId) ?bool {
	// Resolve `$typeof(...)`/`$sizeof(...)`
	c.bake_resolve_comptime_expr(mut code_ast, cond, map[string]TInfo{})
	if code_ast.has_errors() {
		return none
	}
	// Resolve `@os.*`, `@arch.*`, `@d.*`, `@code.*`, etc. and evaluate literal subexpressions.
	c.comptime_resolve_const_expr_at(mut code_ast, cond) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: code_ast.expr(cond).pos_bug())
		return none
	}

	cond_expr := code_ast.expr(cond)
	// Bare identifiers in `$if` must resolve to a `::` known constant.
	if cond_expr is ast.IdentExpr {
		obj, _ := c.facts.find_object(cond_expr.value, ScopeKey.from_id(code_ast.scope_id))
		if obj == none {
			if c.env.has_define(cond_expr.value) {
				// Give a nice error for `$if <ident> { ... }` compiled with `-d <ident>`
				code_ast.errors << w.make_error(.cat, '`\$if ${cond_expr.value} { ... }` is not allowed for `-d ${cond_expr.value}` defines. Use `\$if @d.${cond_expr.value} { ... }` instead',
					pos: cond_expr.pos
				)
				return none
			}
			code_ast.errors << w.make_error(.cat, '"${cond_expr.value}" in `\$if ${cond_expr.value} { ... }` is unknown. Declare it as a `::` constant or use `\$if @d.${cond_expr.value} { ... }` for a `-d` define',
				pos: cond_expr.pos
			)
			return none
		}
	}

	// TODO: this is NOT cool for a strongly types language. Should be fixed ASAP
	if cond_expr is ast.BasicLitExpr {
		match cond_expr.kind {
			.bool { return cond_expr.value == 'true' }
			.integer { return cond_expr.value != '0' }
			.float { return cond_expr.value != '0' && cond_expr.value != '0.0' }
			.string, .cstring { return cond_expr.value.len > 0 }
			.rune { return true }
		}
	}

	// compile to a *throwaway* AST (like `$run`) rewrites should not touch `code_ast`
	cond_pos := code_ast.expr(cond).pos_bug()
	reach_body := c.comptime_reachable_body(code_ast, cond, c.eval.body, '', '') or {
		code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) ${err.msg()}', pos: cond_pos)
		return none
	}
	mut run_ast := ast.AST{
		type:     code_ast.type
		scope_id: code_ast.scope_id
	}
	run_ast.init_pools()
	defer {
		run_ast.free_deep()
	}
	src_ast := unsafe { &code_ast }
	mut run_body := []ast.StmtId{cap: reach_body.len + c.eval.body.len + 2}
	for sid in reach_body {
		run_body << run_ast.copy_stmt_from(src_ast, sid)
	}
	unsafe { reach_body.free() }
	for sid in c.eval.body {
		run_body << run_ast.copy_stmt_from(src_ast, sid)
	}
	cond_copy := run_ast.copy_expr_from(src_ast, cond)
	mut subset_stats := Stats{}
	for sid in run_body {
		subset_stats.add(stats(&run_ast, ast.Node(sid)))
	}
	subset_stats.add(stats(&run_ast, ast.Node(cond_copy)))
	run_body << run_ast.make_stmt(ast.ExprStmt{
		expr: cond_copy
	})
	if c.facts.code.has_context {
		run_body.insert(0, c.make_context_init_stmt(mut run_ast, run_ast.scope_id))
	}
	unsafe { run_ast.body.free() }
	run_ast.body = run_body

	// `run_ast` is *throwaway* so we restore stats after use
	saved_stats := c.facts.stats
	c.facts.stats = subset_stats
	c.comptime_prepare_tmp_run_ast(mut run_ast, '`\$if` condition') or {
		c.facts.stats = saved_stats
		code_ast.errors << w.make_error(.cat, err.msg(), pos: cond_pos)
		return none
	}
	c.facts.stats = saved_stats
	if run_ast.has_errors() {
		code_ast.errors << run_ast.errors
		return none
	}
	value := c.comptime_exec(mut run_ast,
		label:       '`\$if` condition'
		name:        '<temporary \$if>'
		result_type: types.Type(types.primitive(.bool))
		pos:         cond_pos
	) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: cond_pos)
		return none
	}
	return value.text == 'true'
}

enum LoadOrCode {
	load // $load '<file path>'
	code // $code '<source string>'
}

// comptime_load_code returns the `ast.Stmt` nodes parsed from a `$load` file or a `$code` source string.
fn (mut c Cat) comptime_load_code(mut code_ast ast.AST, stmt ast.CompTimeStmt, variant LoadOrCode) ![]ast.StmtId {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	assert (variant == .load && stmt.ident == .load) || (variant == .code && stmt.ident == .code)
	inner_stmt := code_ast.stmt(stmt.stmt) as ast.ExprStmt
	str_expr := (code_ast.expr(inner_stmt.expr) as ast.BasicLitExpr)
	if !str_expr.hints.has(.compile_time_const) {
		directive := if variant == .load { '\$load' } else { '\$code' }
		return error('(${@FILE_LINE}) `${directive}` argument "${str_expr.value}" is not a constant string')
	}

	loaded := c.comptime_load_or_code(mut code_ast, stmt, variant, str_expr.value)!
	// for `spawn`, `thread` or `chan` in loaded code...
	c.inject_async_import(mut code_ast)
	return loaded
}

// comptime_load_or_code returns the `ast.Stmt` nodes parsed from the `$load` file or `$code` source string `value`.
fn (mut c Cat) comptime_load_or_code(mut code_ast ast.AST, stmt ast.CompTimeStmt, variant LoadOrCode, value string) ![]ast.StmtId {
	// $code <...>
	if variant == .code {
		return c.lex_parse_and_merge(mut code_ast, w.Input{
			source: value
			type:   .code
		},
			reset_key:       c.facts.key
			label:           '`\$code`'
			filter_comptime: true
		)
	}

	// $load <...>
	source_file := if input := c.facts.get_input(stmt.pos.input_id) {
		if input.type == .file { input.source } else { '' }
	} else {
		''
	}
	code_file_path := resolve_load_path(value, source_file) or {
		return error('(${@FILE_LINE}) Expected to find file "${value}" for `\$load` statement')
	}

	// Check pre-parse cache
	if cached := c.pre_parsed[code_file_path] {
		$if trace_facts ? {
			eprintln('${c.wtrace.indent('>')} cat ${@FN} using pre-parsed cached file from entry point "${code_file_path}" ...')
		}
		return c.comptime_load_code_cached(mut code_ast, cached, code_file_path)
	}

	// Fallback: lex + parse (not in pre-parse cache)
	return c.lex_parse_and_merge(mut code_ast, w.Input{
		source: code_file_path
		type:   .file
	},
		reset_key:       c.facts.key
		label:           '`\$load` "${code_file_path}"'
		filter_comptime: true
	)
}

// comptime_run_callee returns the callee fn ident of a `$run` call and type scope key.
fn (c &Cat) comptime_run_callee(code_ast &ast.AST, call_expr ast.CallExpr) !(string, ScopeKey) {
	callee_expr := code_ast.expr(call_expr.callee)
	if callee_expr is ast.IdentExpr {
		return callee_expr.value, ScopeKey.from_id(call_expr.scope_id)
	}
	if callee_expr is ast.MemberExpr {
		left := code_ast.expr(callee_expr.left)
		if left is ast.IdentExpr {
			module_ident := left.value
			if module_ast := c.facts.module_ast_of(module_ident, ScopeKey.from_id(left.scope_id)) {
				return callee_expr.ident, ScopeKey.from_id(module_ast.scope_id)
			}
			return error('(${@FILE_LINE}) module "${module_ident}" not found for compile time `\$run` call "${module_ident}.${callee_expr.ident}"')
		}
		return error('(${@FILE_LINE}) unsupported compile time `\$run` callee: left side of MemberExpr is "${left.type_name()}", expected an identifier')
	}
	return error('(${@FILE_LINE}) unsupported compile time `\$run` callee type: "${callee_expr.type_name()}"')
}

// comptime_walk_until_no_pending walks `run_ast` until no comptime nodes is pending resolve.
fn (mut c Cat) comptime_walk_until_no_pending(mut run_ast ast.AST) ! {
	for _ in 0 .. c_comptime_max_walks {
		pending := c.facts.stats.comptime.pending()
		if pending == 0 {
			return
		}
		c.comptime_walk(mut run_ast)!
		if c.facts.stats.comptime.pending() == pending {
			return
		}
	}
}

// comptime_expr_run runs the function in the `$run` expression and returns its value and type.
// `const_ident` is `<const_ident> :: $run ...`. It can be '' for certain types of comptime execution.
fn (mut c Cat) comptime_expr_run(mut code_ast ast.AST, expr ast.CompTimeExpr, const_ident string) ?(ast.ExprId, types.Type) {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	c.facts.stats.comptime.run_expr--
	if c.facts.stats.comptime.const_expr > 0 {
		// make sure `@namespace.ident` are resolved
		c.comptime_const_expr(mut code_ast) or {
			code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
			return none
		}
	}
	assert expr.ident == .run
	match expr.ident {
		.run {
			// Collect templates merged via `$load`/`$code` (or a taken `$if` branch)
			c.collect_poly_templates(mut code_ast)
			if code_ast.has_errors() {
				return none
			}

			call_expr := code_ast.expr(expr.expr) as ast.CallExpr

			// TODO: determine return type more thoroughly
			mut fn_ident, mut type_scope_key := c.comptime_run_callee(code_ast, call_expr) or {
				code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
				return none
			}

			// Build *throwaway* AST with the `$run` call, compile it, run it, get the value it produces
			// TODO: the compile should probably only handle true const nodes, e.g. not `x := y`
			mut run_ast := ast.AST{}
			mut run_body := []ast.StmtId{}
			mut trailing_expr := expr.expr
			mut subset_stats := Stats{}
			$if comptime_run_compile_all ? {
				// NOTE: this can be used for debugging to see if compiling *every top level declaration* works. You may have to
				// bump c_stack_max (e.g. V `-d stack_max=16384`) NOTE: V has had a bug/limit with high values of stack_max in `-prod` mode... *sigh*
				run_ast = code_ast.clone_deep()
				for sid in run_ast.body {
					if is_runtime_only_stmt(run_ast, sid) {
						continue
					}
					s := run_ast.stmt(sid)
					if s is ast.DeclStmt && s.ident == w.c_main_fn_ident {
						continue
					}
					if s is ast.DeclStmt {
						s_value := run_ast.expr(s.value)
						if s_value is ast.CompTimeExpr && s_value.ident == .run
							&& s_value.expr == expr.expr {
							stand_in := run_ast_fn_return_type(run_ast, fn_ident) or {
								code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) compile time `\$run` function "${fn_ident}" was not found in the program',
									pos: expr.pos
								)
								return none
							}
							run_ast.set_stmt(sid, ast.DeclStmt{
								...s
								value: ast.type_default_value_expr(mut run_ast, stand_in,
									run_ast.scope_id)
							})
						}
					}
					run_body << sid
				}
				subset_stats = c.facts.stats
			} $else {
				// Copy only declarations the callee "reaches"/"needs"/"uses".. naming is hard
				reach_body := c.comptime_reachable_body(code_ast, expr.expr, [], fn_ident,
					const_ident) or {
					code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) ${err.msg()}',
						pos: expr.pos
					)
					return none
				}
				run_ast = ast.AST{
					type:     code_ast.type
					scope_id: code_ast.scope_id
				}
				run_ast.init_pools()
				src_ast := unsafe { &code_ast }
				for sid in reach_body {
					run_body << run_ast.copy_stmt_from(src_ast, sid)
				}
				trailing_expr = run_ast.copy_expr_from(src_ast, expr.expr)
				unsafe { reach_body.free() }

				for sid in run_body {
					subset_stats.add(stats(&run_ast, ast.Node(sid)))
				}
				subset_stats.add(stats(&run_ast, ast.Node(trailing_expr)))
			}
			defer {
				run_ast.free_deep()
			}
			run_body << run_ast.make_stmt(ast.ExprStmt{
				expr: trailing_expr
			})
			if c.facts.code.has_context {
				ctx_stmt := c.make_context_init_stmt(mut run_ast, run_ast.scope_id)
				run_body.insert(0, ctx_stmt)
			}
			unsafe { run_ast.body.free() }
			run_ast.body = run_body

			// `run_ast` is *throwaway* so we restore stats after use
			saved_stats := c.facts.stats
			c.facts.stats = subset_stats

			c.comptime_prepare_tmp_run_ast(mut run_ast, '`\$run`') or {
				c.facts.stats = saved_stats
				code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
				return none
			}
			c.facts.stats = saved_stats
			if run_ast.has_errors() {
				code_ast.errors << run_ast.errors
				return none
			}
			// Poly bake may have rewritten `$run` callee to a baked instance...
			trailing := run_ast.expr(trailing_expr)
			if trailing is ast.CallExpr {
				fn_ident, type_scope_key = c.comptime_run_callee(run_ast, trailing) or {
					code_ast.errors << w.make_error(.cat, err.msg(), pos: expr.pos)
					return none
				}
			}
			// NOTE: the fn type is registered while resolving the temporary AST above
			fn_type_wrap, _ := c.facts.find_type_or_error(fn_ident, type_scope_key) or {
				code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) no type found for compile time `\$run` function "${fn_ident}": ${err.msg()}',
					pos: expr.pos
				)
				return none
			}
			assert fn_type_wrap is types.FnType
			fn_type := fn_type_wrap as types.FnType

			// TODO: add support for more compile time known return types
			fn_return_type := fn_type.return_type.get() or {
				code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) compile time `\$run` function "${fn_ident}" does not return a value',
					pos: expr.pos
				)
				return none
			}

			result_type := c.comptime_result_type(fn_return_type, type_scope_key) or {
				code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) compile time `\$run` function "${fn_ident}" returns "${fn_return_type.ident()}". Only values of primitives, `string`, structs and fixed-size arrays of those are supported (no references): ${err.msg()}',
					pos: expr.pos
				)
				return none
			}
			mut hint := ''
			$if !comptime_run_compile_all ? {
				hint = '. NOTE: `\$run` compiles only declarations reachable from "${fn_ident}", the reachable set *may* be incomplete - rebuild W with `-d comptime_run_compile_all` to see if compiling all declarations works...'
			}
			value := c.comptime_exec(mut run_ast,
				label:        '`\$run`'
				name:         match code_ast.type {
					.program { w.c_program_fn_ident }
					.module { w.c_module_fn_ident }
				}
				result_type:  result_type
				compile_hint: hint
				pos:          expr.pos
			) or {
				code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) ${err.msg()}', pos: expr.pos)
				return none
			}
			c.comptime_delete_expr(mut code_ast, expr.expr)

			lit, lit_type := c.comptime_value_lit(mut code_ast, result_type, value, type_scope_key,
				expr.pos) or {
				code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) compile time `\$run` function "${fn_ident}" result unsupported: ${err.msg()}',
					pos: expr.pos
				)
				return none
			}
			return lit, lit_type
		}
		else {
			panic('(${@FILE_LINE}) invalid compile time ident ${expr.ident}')
		}
	}
	panic('(${@FILE_LINE}) this should not happen for a CompTimeExpr')
}

// comptime_rewrite_module rewrites an imported module for a comptime compile.
fn (mut c Cat) comptime_rewrite_module(mut mod_ast ast.AST, mod_alias string) {
	saved_stats := c.module_stats_push(mod_alias)
	saved_rewrite := c.rewrite
	defer {
		c.rewrite.in_passes = saved_rewrite.in_passes
		c.rewrite.is_comptime_compile = saved_rewrite.is_comptime_compile
		c.module_stats_pop(mod_alias, saved_stats)
	}
	c.rewrite.in_passes = true
	c.rewrite.is_comptime_compile = true
	c.resolve_builtin_types(mut mod_ast)
	c.check_module_const_readonly(mod_ast, mod_alias)
	c.rewrite_ast_passes(mut mod_ast)
	c.facts.stats.rewrites++
}

// comptime_rewrite_passes runs the rewrite passes a comptime compile needs on `code_ast`.
fn (mut c Cat) comptime_rewrite_passes(mut code_ast ast.AST) {
	// NOTE: this block can not use `rewrite_ast_passes` because `comptime_eval_block_to_literal` calls this with the *real* program AST rather than a clone :(
	// So list list needs to keep the same order as `rewrite_ast_passes`...
	saved_rewrite := c.rewrite
	defer {
		c.rewrite.in_passes = saved_rewrite.in_passes
		c.rewrite.is_comptime_compile = saved_rewrite.is_comptime_compile
	}
	c.rewrite.in_passes = true
	c.rewrite.is_comptime_compile = true
	c.rewrite_enum_value_exprs(mut code_ast)
	c.rewrite_index_or_exprs(mut code_ast)
	c.rewrite_fixed_array_indexes(mut code_ast)
	c.rewrite_in_array_exprs(mut code_ast)
	c.rewrite_alias_calls(mut code_ast)
	c.rewrite_option_result_returns(mut code_ast)
	c.rewrite_defer_stmts(mut code_ast)
	c.rewrite_array_exprs(mut code_ast)
	c.rewrite_map_exprs(mut code_ast)
	c.rewrite_heap_struct_inits(mut code_ast)
}

// comptime_resolve_types resolves the types of a *throwaway* comptime AST.
fn (mut c Cat) comptime_resolve_types(mut code_ast ast.AST) ! {
	c.resolve_fixed_array_sizes(mut code_ast)
	c.rewrite_fixed_array_inits(mut code_ast)
	// TODO: this should only run once - but it needs twice currently :(
	// It is likely because of missing top-level ordering when this runs
	c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
	c.resolve_types_in(mut code_ast, code_ast.body, ScopeKey.from_id(code_ast.scope_id))!
	c.resolve_builtin_types(mut code_ast)
}

// comptime_prepare_tmp_run_ast prepares a *throwaway* comptime AST `run_ast` for compilation.
fn (mut c Cat) comptime_prepare_tmp_run_ast(mut run_ast ast.AST, label string) ! {
	// /start Poly bake process and passes (stops at `c_comptime_max_walks` (re)tries)
	c.comptime_walk_until_no_pending(mut run_ast)!
	if run_ast.has_errors() {
		return
	}
	c.comptime_bake_poly(mut run_ast)!
	if run_ast.has_errors() {
		msg := run_ast.errors[0].text
		run_ast.errors.clear()
		return error('(${@FILE_LINE}) comptime (${label}) polymorphic instantiation failed: ${msg}')
	}
	// baked instances could have comptime nodes also ...
	c.comptime_walk_until_no_pending(mut run_ast)!
	if run_ast.has_errors() {
		return
	}
	// /end Poly bake process and passes
	c.comptime_rewrite_for_compile_time_compile(mut run_ast, true)!
	if run_ast.has_errors() {
		// NOTE: compiling an errored AST panics on un-rewritten nodes
		msg := run_ast.errors[0].text
		run_ast.errors.clear()
		return error('(${@FILE_LINE}) comptime (${label}) rewrite failed: ${msg}')
	}
}

// comptime_rewrite_for_compile_time_compile rewrites the modules and resolves the types of the temporary `code_ast`
// used for `$run`/`$if` compiles.
fn (mut c Cat) comptime_rewrite_for_compile_time_compile(mut code_ast ast.AST, own_ast bool) ! {
	c.comptime_resolve_types(mut code_ast)!
	if code_ast.has_errors() {
		return
	}
	if own_ast {
		c.rewrite_asserts(mut code_ast, unresolved: true)
	}

	if own_ast {
		enum_casts := c.comptime_generate_enum_cast_fns(mut code_ast)!
		if enum_casts.len > 0 {
			c.resolve_types_in(mut code_ast, enum_casts, ScopeKey.from_id(code_ast.scope_id))!
			c.resolve_builtin_types(mut code_ast)
		}
		// `rewrite_string_inter` need implicit `.str()` methods.
		generated := c.generate_str_methods_for_comptime(mut code_ast)!
		if generated.len > 0 {
			key := ScopeKey.from_id(code_ast.scope_id)
			// NOTE: as opposed to `comptime_resolve_types`, this should not need to be run twice..,
			// c.resolve_types_in(mut code_ast, generated, key)!
			c.resolve_types_in(mut code_ast, generated, key)!
			c.resolve_builtin_types(mut code_ast)
		}
	}
	if code_ast.has_errors() {
		return
	}

	c.resolve_spawn_types(mut code_ast)!

	mut rewritten := []string{cap: c.facts.modules.len}
	for mod_alias in c.facts.modules.keys() {
		if mod_alias in c.comptime_rewritten_modules {
			mod_stats := c.facts.ast_stats[mod_alias] or { Stats{} }
			if mod_stats.pending_rewrite() == 0 {
				continue
			}
		}
		mut mod_ast := c.facts.modules[mod_alias] or { continue }
		if mod_ast.body.len == 0 {
			continue
		}
		c.comptime_rewrite_module(mut mod_ast, mod_alias)
		c.facts.modules[mod_alias] = mod_ast
		c.comptime_rewritten_modules[mod_alias] = true
		rewritten << mod_alias
	}

	c.comptime_rewrite_passes(mut code_ast)

	// run with comptime rewrite state *restored*
	c.rewrite_method_receivers(mut code_ast)
	c.rewrite_string_inter(mut code_ast)
	if own_ast {
		c.rewrite_print_calls(mut code_ast)
	}

	mut unchanged := []string{cap: c.facts.modules.len}
	for mod_alias, mod_ast in c.facts.modules {
		if mod_alias !in rewritten {
			unchanged << mod_ast.scope_id
		}
	}
	c.facts.access_table.keep_only(unchanged)
	c.const_keys = map[string]bool{}
	c.const_scopes = map[string]bool{}
	c.resolve_access(mut code_ast)

	// NOTE: builtin is NOT skipped here (unlike at runtime)
	for mod_alias in rewritten {
		mut mod_ast := c.facts.modules[mod_alias] or { continue }
		if mod_ast.body.len == 0 {
			continue
		}
		c.resolve_access(mut mod_ast)
		if mod_ast.errors.len > 0 {
			// module errors are program errors
			code_ast.errors << mod_ast.errors
			mod_ast.errors = []
		}
		c.facts.modules[mod_alias] = mod_ast
	}
}

// comptime_eval_block_to_literal runs `c.eval.body` followed by `result_expr` and returns a `BasicLitExpr` with the result value.
fn (mut c Cat) comptime_eval_block_to_literal(mut code_ast ast.AST, result_expr ast.ExprId) ?ast.ExprId {
	result := code_ast.expr(result_expr)
	result_pos := result.pos_bug()
	inferred := c.infer_type_from_expr(code_ast, ScopeKey.from_id(code_ast.scope_id),
		result) or {
		code_ast.errors << w.make_error(.cat, '(${@FILE_LINE}) cannot infer type for `\$if` expression branch result: ${err.msg()}',
			pos: result_pos
		)
		return none
	}
	mut final_type := c.resolve_type(inferred, ScopeKey.from_id(code_ast.scope_id)).default_type()
	if final_type !is types.Primitive {
		code_ast.errors << w.make_error(.cat, '`\$if` expression branches with intermediate statements must produce a primitive value (got `${final_type.debug()}`). Use `\$run` for complex comptime evaluations. Transferring heap allocated objects and pointers is not supported, though',
			pos: result_pos
		)
		return none
	}
	prim := final_type as types.Primitive

	orig_body := code_ast.body
	mut run_body := []ast.StmtId{}
	for stmt_id in code_ast.body {
		s := code_ast.stmt(stmt_id)
		if s is ast.AssertStmt {
			continue
		}
		if s is ast.DeclStmt && s.ident == w.c_main_fn_ident {
			continue
		}
		run_body << stmt_id
	}
	for body_stmt_id in c.eval.body {
		run_body << body_stmt_id
	}
	run_body << code_ast.make_stmt(ast.ExprStmt{
		expr: result_expr
	})
	code_ast.body = run_body
	defer {
		code_ast.body = orig_body
	}

	c.comptime_rewrite_for_compile_time_compile(mut code_ast, false) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: result_pos)
		return none
	}
	value := c.comptime_exec(mut code_ast,
		label:       '`\$if` expression'
		name:        match code_ast.type {
			.program { w.c_program_fn_ident }
			.module { w.c_module_fn_ident }
		}
		result_type: final_type
		pos:         result_pos
	) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: result_pos)
		return none
	}
	return comptime_literal_to_basic_lit(mut code_ast, prim, value.text, result_pos) or {
		code_ast.errors << w.make_error(.cat, err.msg(), pos: result_pos)
		return none
	}
}

// comptime_if_error reports a `$if` whose condition could not be evaluated, unless the
// evaluation already recorded why.
fn (c &Cat) comptime_if_error(mut code_ast ast.AST, pos w.Pos) {
	if code_ast.has_errors() {
		return
	}
	code_ast.errors << w.make_error(.cat, 'cannot evaluate this `\$if` condition at compile time',
		pos: pos
	)
}

fn (mut c Cat) comptime_walk(mut code_ast ast.AST) ! {
	$if trace_comptime ? {
		c.trace('>', @FN)
		defer(fn) { c.trace('<', @FN) }
		unsafe {} // BUG: fixes (TS?) syntax highlighting :(
	}
	c.facts.reset_key(counts: true)
	for stmt_id in code_ast.body {
		if c.facts.stats.comptime.total() == 0 {
			break
		}
		c.comptime_walk_stmt(mut code_ast, stmt_id) or {
			code_ast.error('(${@FILE_LINE}) ${err.msg()}',
				pos: code_ast.stmt(stmt_id).pos
			)
			return
		}
	}
}

// comptime_walk_stmt recursively walks statements to resolve remaining comptime AST nodes.
fn (mut c Cat) comptime_walk_stmt(mut code_ast ast.AST, stmt_id ast.StmtId) ! {
	if c.facts.stats.comptime.total() == 0 {
		return
	}
	stmt := code_ast.stmt(stmt_id)
	c.facts.scope_enter(stmt)
	defer { c.facts.scope_leave(code_ast.stmt(stmt_id)) }
	match stmt {
		ast.BreakStmt, ast.ContinueStmt, ast.SemicolonStmt, ast.AliasDeclStmt {}
		ast.BlockStmt {
			for child_id in stmt.body {
				c.comptime_walk_stmt(mut code_ast, child_id)!
			}
		}
		ast.ExprStmt {
			c.comptime_walk_expr(mut code_ast, stmt.expr)!
		}
		ast.ForStmt {
			if stmt.init != ast.c_nothing {
				c.comptime_walk_stmt(mut code_ast, stmt.init)!
			}
			if stmt.cond != ast.c_nothing {
				c.comptime_walk_expr(mut code_ast, stmt.cond)!
			}
			if stmt.incr != ast.c_nothing {
				c.comptime_walk_expr(mut code_ast, stmt.incr)!
			}
			c.comptime_walk_stmt(mut code_ast, stmt.body)!
		}
		ast.DeclStmt {
			// TODO: can this be different at this stage of developement?
			// Resolve module.member references
			value := code_ast.expr(stmt.value)
			if value is ast.MemberExpr {
				left := code_ast.expr(value.left)
				if left is ast.IdentExpr {
					module_ident := left.value
					if mod := c.facts.module_ast_of(module_ident, ScopeKey.from_id(left.scope_id)) {
						for mod_stmt_id in mod.body {
							mod_stmt := mod.stmt(mod_stmt_id)
							if mod_stmt is ast.DeclStmt {
								if mod_stmt.ident == value.ident {
									if mod.expr(mod_stmt.value).is_literal() {
										// Copy literal from module pool into code_ast pool
										new_val := code_ast.make_expr(mod.expr(mod_stmt.value))
										code_ast.set_stmt(stmt_id, ast.DeclStmt{
											...stmt
											value: new_val
										})
										break
									}
								}
							}
						}
					}
				}
			}

			// Re-read in case modified above
			cur_stmt := code_ast.stmt(stmt_id)
			if cur_stmt is ast.DeclStmt {
				cur_value := code_ast.expr(cur_stmt.value)
				if cur_value is ast.CompTimeExpr {
					match cur_value.ident {
						.run {
							// `var := $run fn()` is invalid; emit error directly
							if !cur_stmt.hints.has(.const) {
								inner_expr := code_ast.expr(cur_value.expr)
								end_pos := if inner_expr is ast.CallExpr && inner_expr.args.len > 0 {
									code_ast.expr(inner_expr.args.last()).pos_bug()
								} else {
									inner_expr.pos_bug()
								}
								code_ast.errors << w.make_error(.cat, 'can not assign compile time value to runtime variable, use `::` for declaring constants',
									pos: cur_stmt.pos.extend(end_pos)
								)
								return
							}
							new_val, rt := c.comptime_expr_run(mut code_ast, cur_value,
								cur_stmt.ident) or { return }
							mut hint := cur_stmt.type_hint
							if hint.is_unknown() {
								hint = rt
							}
							code_ast.set_stmt(stmt_id, ast.DeclStmt{
								...cur_stmt
								value:     new_val
								type_hint: hint
							})
						}
						.if {
							c.facts.stats.comptime.if_expr--
							if_expr := code_ast.expr(cur_value.expr)
							if if_expr is ast.IfExpr {
								mut new_val := cur_stmt.value
								c.eval = ComptimeEval{}
								value_expr_id := c.comptime_if_expr(mut code_ast, if_expr) or {
									c.comptime_if_error(mut code_ast, cur_stmt.pos)
									return
								}
								if value_expr_id != ast.c_nothing {
									resolved := code_ast.expr(value_expr_id)
									if resolved is ast.FnExpr && !resolved.is_method {
										rebind_anon_fn(mut code_ast, value_expr_id, resolved,
											cur_stmt.ident, cur_stmt.scope_id)
									}
									new_val = value_expr_id
								}
								code_ast.set_stmt(stmt_id, ast.DeclStmt{ ...cur_stmt, value: new_val })
							}
						}
						.sizeof {
							new_val := c.comptime_expr_sizeof(mut code_ast, cur_value) or {
								code_ast.error('(${@FILE_LINE}) ${err.msg()}',
									pos: cur_stmt.pos
								)
								return
							}
							code_ast.set_stmt(stmt_id, ast.DeclStmt{ ...cur_stmt, value: new_val })
						}
						.offsetof {
							new_val := c.comptime_expr_offsetof(mut code_ast, cur_value) or {
								code_ast.error('(${@FILE_LINE}) ${err.msg()}',
									pos: cur_stmt.pos
								)
								return
							}
							code_ast.set_stmt(stmt_id, ast.DeclStmt{ ...cur_stmt, value: new_val })
						}
						.typeof {
							// resolved by the comptime_walk_expr call below
						}
						else {
							return error('(${@FILE_LINE}) unexpected or unimplemented CompTimeExpr "${cur_value.ident}"')
						}
					}
				}
				// Walk the value expression
				final_stmt := code_ast.stmt(stmt_id) as ast.DeclStmt
				c.comptime_walk_expr(mut code_ast, final_stmt.value)!
			}
		}
		ast.UnionOrStructDeclStmt {
			for field in stmt.fields {
				if field.default != ast.c_nothing {
					c.comptime_walk_expr(mut code_ast, field.default)!
				}
			}
		}
		ast.EnumDeclStmt {
			for field in stmt.fields {
				if field.value != ast.c_nothing {
					c.comptime_walk_expr(mut code_ast, field.value)!
				}
			}
		}
		ast.DeferStmt {
			c.comptime_walk_stmt(mut code_ast, stmt.body)!
		}
		ast.ContextPushStmt {
			c.comptime_walk_stmt(mut code_ast, stmt.body)!
		}
		ast.AssertStmt {
			c.comptime_walk_expr(mut code_ast, stmt.expr)!
			c.comptime_walk_expr(mut code_ast, stmt.message)!
		}
		ast.PrintStmt {
			c.comptime_walk_expr(mut code_ast, stmt.expr)!
		}
		ast.ReturnStmt {
			if stmt.expr != ast.c_nothing {
				c.comptime_walk_expr(mut code_ast, stmt.expr)!
			}
		}
		ast.CompTimeStmt {
			match stmt.ident {
				.load, .code {
					if stmt.ident == .load {
						c.facts.stats.comptime.load_stmt--
					} else {
						c.facts.stats.comptime.code_stmt--
					}
					variant := if stmt.ident == .load {
						LoadOrCode.load
					} else {
						LoadOrCode.code
					}
					loaded_ids := c.comptime_load_code(mut code_ast, stmt, variant) or {
						if err.msg() != c_import_errors_reported {
							code_ast.error('(${@FILE_LINE}) ${err.msg()}',
								pos: stmt.pos
							)
						}
						return
					}
					// The rest of `$load` / `$code`'s AST is no longer referenced after handling
					code_ast.delete_stmt(stmt.stmt)
					code_ast.set_stmt(stmt_id, ast.BlockStmt{
						pos:       stmt.pos
						body:      loaded_ids
						is_scoped: false
						scope_id:  '${w.c_unused_scope_id} (.load/.code comptime_walk_stmt)'
					})
				}
				.import {
					c.comptime_import(mut code_ast, stmt) or {
						if err.msg() != c_import_errors_reported {
							code_ast.error('(${@FILE_LINE}) ${err.msg()}',
								pos: stmt.pos
							)
						}
						return
					}
					// The rest of `$import`'s AST is no longer referenced after handling
					code_ast.delete_stmt(stmt.stmt)
					code_ast.set_stmt(stmt_id, ast.BlockStmt{
						pos:       stmt.pos
						is_scoped: false
						scope_id:  '${w.c_unused_scope_id} (.import comptime_walk_stmt)'
					})
				}
				.if {
					c.facts.stats.comptime.if_stmt--
					body_ids := c.comptime_if(mut code_ast, stmt) or {
						c.comptime_if_error(mut code_ast, stmt.pos)
						return
					}
					if body_ids.len > 0 {
						code_ast.set_stmt(stmt_id, ast.BlockStmt{
							pos:       stmt.pos
							body:      body_ids
							is_scoped: false
							scope_id:  '${w.c_unused_scope_id} (.if comptime_walk_stmt)'
						})
					} else {
						code_ast.set_stmt(stmt_id, ast.SemicolonStmt{
							pos: stmt.pos
						})
					}
				}
				.println, .print, .eprintln, .eprint {
					c.comptime_stmt_print(mut code_ast, stmt, stmt.ident)
					code_ast.set_stmt(stmt_id, ast.SemicolonStmt{
						pos: stmt.pos
					})
				}
				.error {
					c.comptime_stmt_error(mut code_ast, stmt)
					code_ast.set_stmt(stmt_id, ast.SemicolonStmt{
						pos: stmt.pos
					})
				}
				.for {
					c.facts.stats.comptime.for_stmt--
					body_ids := c.comptime_for(mut code_ast, stmt) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: stmt.pos
						)
						return
					}
					if body_ids.len > 0 {
						code_ast.set_stmt(stmt_id, ast.BlockStmt{
							pos:       stmt.pos
							body:      body_ids
							is_scoped: false
							scope_id:  '${w.c_unused_scope_id} (.for comptime_walk_stmt)'
						})
					} else {
						code_ast.set_stmt(stmt_id, ast.SemicolonStmt{
							pos: stmt.pos
						})
					}
				}
				else {}
			}
		}
		else {
			panic('(${@FILE_LINE}) unimplemented stmt: ${stmt}')
		}
	}
}

// comptime_walk_expr recursively walks expressions to resolve nested compile-time constructs.
fn (mut c Cat) comptime_walk_expr(mut code_ast ast.AST, expr_id ast.ExprId) ! {
	if expr_id == ast.c_nothing || c.facts.stats.comptime.total() == 0 {
		return
	}
	expr := code_ast.expr(expr_id)
	c.facts.scope_enter(expr)
	defer { c.facts.scope_leave(code_ast.expr(expr_id)) }
	match expr {
		ast.FnExpr {
			block := code_ast.stmt(expr.body) as ast.BlockStmt
			for child_id in block.body {
				c.comptime_walk_stmt(mut code_ast, child_id)!
			}
		}
		ast.InfixExpr {
			c.comptime_walk_expr(mut code_ast, expr.left)!
			c.comptime_walk_expr(mut code_ast, expr.right)!
		}
		ast.MemberExpr {
			// `$typeof(T).name`/`.size`/`.kind` to literal
			left := code_ast.expr(expr.left)
			if left is ast.CompTimeExpr && left.ident == .typeof
				&& expr.ident in ['name', 'size', 'kind'] {
				ti := c.comptime_typeof_tinfo(&code_ast, left as ast.CompTimeExpr) or {
					if !c.typeof_late {
						if int(expr_id) !in c.typeof_deferred {
							c.typeof_deferred[int(expr_id)] = true
							c.facts.stats.comptime.typeof_expr--
						}
						return
					}
					code_ast.error('(${@FILE_LINE}) ${err.msg()}',
						pos: expr.pos
					)
					return
				}
				c.facts.stats.comptime.typeof_expr--
				match expr.ident {
					'name' {
						code_ast.set_expr(expr_id, ast.BasicLitExpr{
							pos:   expr.pos
							kind:  .string
							value: ti.name
						})
					}
					'size' {
						code_ast.set_expr(expr_id, ast.BasicLitExpr{
							pos:   expr.pos
							kind:  .integer
							value: '${ti.size}'
						})
					}
					else {
						kind_id := typeinfo_kind_expr(mut code_ast, ti.kind, expr.pos)
						code_ast.set_expr(expr_id, code_ast.expr(kind_id))
						code_ast.set_expr(kind_id, ast.MarkExpr{ pos: expr.pos, kind: .deleted })
					}
				}
				return
			}
			c.comptime_walk_expr(mut code_ast, expr.left)!
		}
		ast.CallExpr {
			c.comptime_walk_expr(mut code_ast, expr.callee)!
			for arg_id in expr.args {
				c.comptime_walk_expr(mut code_ast, arg_id)!
			}
			if expr.or_block != ast.c_nothing {
				c.comptime_walk_stmt(mut code_ast, expr.or_block)!
			}
		}
		ast.GroupExpr, ast.CastExpr {
			c.comptime_walk_expr(mut code_ast, expr.expr)!
		}
		ast.PrefixExpr {
			c.comptime_walk_expr(mut code_ast, expr.right)!
		}
		ast.AssignExpr {
			c.comptime_walk_expr(mut code_ast, expr.left)!
			c.comptime_walk_expr(mut code_ast, expr.right)!
		}
		ast.IndexExpr {
			c.comptime_walk_expr(mut code_ast, expr.left)!
			c.comptime_walk_expr(mut code_ast, expr.index)!
			if expr.or_block != ast.c_nothing {
				c.comptime_walk_stmt(mut code_ast, expr.or_block)!
			}
		}
		ast.UnionOrStructInitExpr {
			for kv in expr.fields {
				c.comptime_walk_expr(mut code_ast, kv.value)!
			}
		}
		ast.ArrayInitExpr {
			for eid in expr.exprs {
				c.comptime_walk_expr(mut code_ast, eid)!
			}
			for child in [expr.init, expr.cap, expr.len, expr.allocator]! {
				c.comptime_walk_expr(mut code_ast, child)!
			}
		}
		ast.MapInitExpr {
			for kv in expr.kv_exprs {
				c.comptime_walk_expr(mut code_ast, kv.key)!
				c.comptime_walk_expr(mut code_ast, kv.value)!
			}
			c.comptime_walk_expr(mut code_ast, expr.allocator)!
		}
		ast.StringInterLitExpr {
			for eid in expr.expr_ids {
				c.comptime_walk_expr(mut code_ast, eid)!
			}
		}
		ast.IfExpr {
			c.comptime_walk_expr(mut code_ast, expr.cond)!
			c.comptime_walk_stmt(mut code_ast, expr.body)!
			for el in expr.elseif {
				c.comptime_walk_expr(mut code_ast, el.cond)!
				c.comptime_walk_stmt(mut code_ast, el.body)!
			}
			if expr.else != ast.c_nothing {
				c.comptime_walk_stmt(mut code_ast, expr.else)!
			}
		}
		ast.CompTimeExpr {
			match expr.ident {
				.run {
					new_val, _ := c.comptime_expr_run(mut code_ast, expr, '') or { return }
					// Replace the expression in the pool with the result
					code_ast.set_expr(expr_id, code_ast.expr(new_val))
				}
				.sizeof {
					new_val := c.comptime_expr_sizeof(mut code_ast, expr) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: expr.pos
						)
						return
					}
					code_ast.set_expr(expr_id, code_ast.expr(new_val))
				}
				.offsetof {
					new_val := c.comptime_expr_offsetof(mut code_ast, expr) or {
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: expr.pos
						)
						return
					}
					code_ast.set_expr(expr_id, code_ast.expr(new_val))
				}
				.typeof {
					new_val := c.comptime_expr_typeof(mut code_ast, expr) or {
						if !c.typeof_late {
							if int(expr_id) !in c.typeof_deferred {
								c.typeof_deferred[int(expr_id)] = true
								c.facts.stats.comptime.typeof_expr--
							}
							return
						}
						code_ast.error('(${@FILE_LINE}) ${err.msg()}',
							pos: expr.pos
						)
						return
					}
					code_ast.set_expr(expr_id, code_ast.expr(new_val))
				}
				else {
					return error('(${@FILE_LINE}) unexpected or unimplemented CompTimeExpr "${expr.ident}"')
				}
			}
		}
		else {
			// TODO: implement support for more expr types here
		}
	}
}

// comptime_expr_text returns the compile time text of `print_expr` for `$println`/`$error` statements.
// String interpolation can only be done if every `${...}` part is a literal or `::` constant.
// `none` is returned (and an AST error set) if a `${...}` part can not be resolved.
fn (mut c Cat) comptime_expr_text(mut code_ast ast.AST, print_expr ast.Expr, pos w.Pos) ?string {
	if lit := ast.expr_literal_string(print_expr) {
		return lit
	}
	if print_expr is ast.StringInterLitExpr {
		if text := c.comptime_resolve_string_inter(&code_ast, print_expr) {
			return text
		}
		code_ast.errors << w.make_error(.cat, 'compile time `\${...}` only supports literals and `::` constants',
			pos: pos
		)
		return none
	}
	return print_expr.scope_string(&code_ast)
}

// comptime_string_inter_to_lit replace one `@comptime` interpolation at `id` with a string literal.
// comptime_string_inter_to_lit returns `false` if a `${...}` part can not be resolved (yet)
fn (mut c Cat) comptime_string_inter_to_lit(mut code_ast ast.AST, id ast.ExprId, sil ast.StringInterLitExpr) bool {
	text := c.comptime_resolve_string_inter(&code_ast, sil) or { return false }
	for part_id in sil.expr_ids {
		code_ast.delete_expr(part_id)
	}
	c.facts.stats.desugar.string_inter_expr--
	code_ast.set_expr(id, ast.BasicLitExpr{
		pos:   sil.pos
		kind:  .string
		delim: sil.delim
		value: text
		hints: .const | .compile_time_const
	})
	return true
}

// comptime_marked_string_inters_to_lits replace all resolvable `@comptime` interpolations in `code_ast` with string literals.
fn (mut c Cat) comptime_marked_string_inters_to_lits(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.string_inter_expr == 0 {
		return
	}
	original_len := code_ast.exprs.len
	for i in 0 .. original_len {
		id := ast.ExprId(i)
		expr := code_ast.expr(id)
		if expr is ast.StringInterLitExpr {
			if expr.is_comptime {
				c.comptime_string_inter_to_lit(mut code_ast, id, expr)
			}
		}
	}
}

// comptime_resolve_string_inter returns the resolved text of `sil`, or `none` if any `${...}` part is not a literal or `::` constant.
fn (c &Cat) comptime_resolve_string_inter(code_ast &ast.AST, sil ast.StringInterLitExpr) ?string {
	const_strs := c.collect_const_strings(code_ast)
	mut text := sil.values[0] or { '' }
	for j, part_id in sil.expr_ids {
		if sil.fmts[j] or { '' } != '' {
			return none
		}
		part := c.const_string_of(code_ast, part_id, const_strs) or { return none }
		text += part
		text += sil.values[j + 1] or { '' }
	}
	return text
}

// comptime_stmt_print executes `$print`, `$println`, `$eprint`, `$eprintln` statements.
// Callers are responsible for removing/replacing the node in the AST.
fn (mut c Cat) comptime_stmt_print(mut code_ast ast.AST, stmt ast.CompTimeStmt, ident w.CompileTimeIdent) {
	c.facts.stats.comptime.println_stmt--
	inner_stmt := code_ast.stmt(stmt.stmt)
	if inner_stmt is ast.ExprStmt {
		inner_expr := code_ast.expr(inner_stmt.expr)
		print_expr := if inner_expr is ast.GroupExpr {
			code_ast.expr(inner_expr.expr)
		} else {
			inner_expr
		}
		if text := c.comptime_expr_text(mut code_ast, print_expr, stmt.pos) {
			if !c.comptime_exec_results.is_collecting() {
				match ident {
					.println { println(text) }
					.print { print(text) }
					.eprintln { eprintln(text) }
					.eprint { eprint(text) }
					else {}
				}
			}

			// TODO: for `print` and `eprint` this is not desired
			flush_stdout()
			flush_stderr()
		}
	} else {
		code_ast.errors << w.make_error(.cat, 'expected expression as argument for `\$${ident}`, but got "${inner_stmt.type_name()}"',
			pos: stmt.pos
		)
	}
	c.comptime_delete_stmt(mut code_ast, stmt.stmt)
}

// comptime_stmt_error executes `$error` statements by emitting a compile error.
// Callers are responsible for removing/replacing the node in the AST.
fn (mut c Cat) comptime_stmt_error(mut code_ast ast.AST, stmt ast.CompTimeStmt) {
	c.facts.stats.comptime.error_stmt--
	inner_stmt := code_ast.stmt(stmt.stmt)
	if inner_stmt is ast.ExprStmt {
		inner_expr := code_ast.expr(inner_stmt.expr)
		err_expr := if inner_expr is ast.GroupExpr {
			code_ast.expr(inner_expr.expr)
		} else {
			inner_expr
		}
		if msg := c.comptime_expr_text(mut code_ast, err_expr, stmt.pos) {
			code_ast.errors << w.make_error(.cat, msg,
				pos: stmt.pos
			)
		}
	} else {
		code_ast.errors << w.make_error(.cat, 'expected string expression as argument for `\$error`, but got "${inner_stmt.type_name()}"',
			pos: stmt.pos
		)
	}
	c.comptime_delete_stmt(mut code_ast, stmt.stmt)
}

// comptime_expr_sizeof evaluates a `$sizeof` CompTimeExpr and returns an ExprId for the resulting IntegerLitExpr.
fn (mut c Cat) comptime_expr_sizeof(mut code_ast ast.AST, expr ast.CompTimeExpr) !ast.ExprId {
	c.facts.stats.comptime.sizeof_expr--
	assert expr.ident == .sizeof
	if expr.poly_args.len == 1 {
		// `$sizeof(&T)` / `$sizeof([N]T)`
		ti := c.typeinfo_from_type(code_ast, expr.poly_args[0], [], true) or {
			return error('`\$sizeof`: ${err.msg()}')
		}
		return code_ast.make_expr(ast.BasicLitExpr{
			pos:   expr.pos
			kind:  .integer
			value: '${ti.size}'
		})
	}
	inner := code_ast.expr(expr.expr)
	type_name := if inner is ast.GroupExpr {
		e := code_ast.expr(inner.expr)
		if e is ast.IdentExpr {
			e.value
		} else {
			return error('`\$sizeof` expects a type identifier, got ${e.type_name()}')
		}
	} else if inner is ast.IdentExpr {
		inner.value
	} else {
		return error('`\$sizeof` expects a type identifier, got ${inner.type_name()}')
	}
	size := match type_name {
		'i8' {
			int(sizeof(i8))
		}
		'i16' {
			int(sizeof(i16))
		}
		'i32', 'int' {
			int(sizeof(int))
		}
		'i64' {
			int(sizeof(i64))
		}
		'isize', 'usize' {
			// the target's, not this compiler's (`-arch` cross builds)
			int(c.layout.pointer_size)
		}
		'u8' {
			int(sizeof(u8))
		}
		'u16' {
			int(sizeof(u16))
		}
		'u32' {
			int(sizeof(u32))
		}
		'u64' {
			int(sizeof(u64))
		}
		'f32' {
			int(sizeof(f32))
		}
		'f64' {
			int(sizeof(f64))
		}
		'bool' {
			int(sizeof(bool))
		}
		'char' {
			int(sizeof(char))
		}
		else {
			ti := c.typeinfo_from_ident(code_ast, type_name) or {
				return error('`\$sizeof`: ${err.msg()}')
			}
			ti.size
		}
	}
	return code_ast.make_expr(ast.BasicLitExpr{
		pos:   expr.pos
		kind:  .integer
		value: '${size}'
	})
}

// comptime_expr_offsetof evaluates a `$offsetof` CompTimeExpr and returns an ExprId for the resulting IntegerLitExpr.
fn (mut c Cat) comptime_expr_offsetof(mut code_ast ast.AST, expr ast.CompTimeExpr) !ast.ExprId {
	c.facts.stats.comptime.offsetof_expr--
	assert expr.ident == .offsetof
	mut inner := code_ast.expr(expr.expr)
	if inner is ast.GroupExpr {
		inner = code_ast.expr((inner as ast.GroupExpr).expr)
	}
	if inner !is ast.MemberExpr {
		return error('`\$offsetof` expects `<TypeIdent>.<field>`, got ${inner.type_name()}')
	}
	member := inner as ast.MemberExpr
	left := code_ast.expr(member.left)
	if left !is ast.IdentExpr {
		return error('`\$offsetof` expects `<TypeIdent>.<field>`, got ${left.type_name()} left of `.`')
	}
	type_name := (left as ast.IdentExpr).value
	ti := c.typeinfo_from_ident(code_ast, type_name) or {
		return error('`\$offsetof`: ${err.msg()}')
	}
	if ti.kind != w.c_typeinfo_kind_struct && ti.kind != w.c_typeinfo_kind_union {
		return error('`\$offsetof`: "${type_name}" is a ${ti.kind}, expected a struct or union')
	}
	for f in ti.fields {
		if f.name == member.ident {
			return code_ast.make_expr(ast.BasicLitExpr{
				pos:   expr.pos
				kind:  .integer
				value: '${f.offset}'
			})
		}
	}
	return error('`\$offsetof`: "${type_name}" has no field "${member.ident}"')
}

pub fn stats(code_ast &ast.AST, node ast.Node) Stats {
	mut s := Stats{}
	match node {
		ast.AST {
			for stmt_id in node.body {
				s.add(stats_stmt(code_ast, code_ast.stmt(stmt_id)))
			}
		}
		ast.StmtId {
			s.add(stats_stmt(code_ast, code_ast.stmt(node)))
		}
		ast.ExprId {
			s.add(stats_expr(code_ast, code_ast.expr(node)))
		}
	}
	return s
}

pub fn stats_stmt(code_ast &ast.AST, stmt ast.Stmt) Stats {
	mut s := Stats{}
	match stmt {
		ast.CompTimeStmt {
			match stmt.ident {
				.if {
					s.comptime.if_stmt++
					s.add(stats_stmt(code_ast, code_ast.stmt(stmt.stmt)))
				}
				.load {
					s.comptime.load_stmt++
					s.add(stats(code_ast, ast.Node(stmt.stmt)))
				}
				.code {
					s.comptime.code_stmt++
					s.add(stats(code_ast, ast.Node(stmt.stmt)))
				}
				.import {
					s.comptime.import_stmt++
					s.add(stats(code_ast, ast.Node(stmt.stmt)))
				}
				.println, .print, .eprintln, .eprint {
					s.comptime.println_stmt++
				}
				.error {
					s.comptime.error_stmt++
				}
				.for {
					s.comptime.for_stmt++
					s.add(stats_stmt(code_ast, code_ast.stmt(stmt.stmt)))
				}
				else {}
			}
		}
		ast.BlockStmt {
			for st_id in stmt.body {
				s.add(stats_stmt(code_ast, code_ast.stmt(st_id)))
			}
		}
		ast.DeclStmt {
			s.add(stats_expr(code_ast, code_ast.expr(stmt.value)))
		}
		ast.AssertStmt {
			s.add(stats_expr(code_ast, code_ast.expr(stmt.expr)))
			if stmt.message != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(stmt.message)))
			}
		}
		ast.PrintStmt {
			s.add(stats_expr(code_ast, code_ast.expr(stmt.expr)))
		}
		ast.ForStmt {
			if stmt.init != ast.c_nothing {
				s.add(stats_stmt(code_ast, code_ast.stmt(stmt.init)))
			}
			if stmt.cond != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(stmt.cond)))
			}
			if stmt.incr != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(stmt.incr)))
			}
			s.add(stats_stmt(code_ast, code_ast.stmt(stmt.body)))
		}
		ast.ExprStmt {
			s.add(stats_expr(code_ast, code_ast.expr(stmt.expr)))
		}
		ast.ReturnStmt {
			if stmt.expr != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(stmt.expr)))
			}
		}
		ast.DeferStmt {
			s.defer.defer_stmt++
			s.add(stats_stmt(code_ast, code_ast.stmt(stmt.body)))
		}
		ast.ContextPushStmt {
			s.add(stats_stmt(code_ast, code_ast.stmt(stmt.body)))
		}
		ast.UnionOrStructDeclStmt {
			for field in stmt.fields {
				if field.default != ast.c_nothing {
					mut sub := stats_expr(code_ast, code_ast.expr(field.default))
					// Mimic what the parser would have done for array/map/heap desugar for field defaults (they are special/not counted)
					sub.desugar.array_init_expr = 0
					sub.desugar.map_init_expr = 0
					sub.desugar.heap_init_expr = 0
					s.add(sub)
				}
			}
		}
		ast.EnumDeclStmt {
			for field in stmt.fields {
				if field.value != ast.c_nothing {
					s.add(stats_expr(code_ast, code_ast.expr(field.value)))
				}
			}
		}
		ast.BreakStmt, ast.ContinueStmt, ast.ErrorStmt, ast.SemicolonStmt, ast.CBlockStmt,
		ast.ImportStmt, ast.AliasDeclStmt, ast.MarkStmt {
			// Control-flow and the remaining declaration stmts contain no comptime constructs... yet?
		}
	}
	return s
}

pub fn stats_expr(code_ast &ast.AST, expr ast.Expr) Stats {
	mut s := Stats{}
	match expr {
		ast.CompTimeExpr {
			match expr.ident {
				.run {
					s.comptime.run_expr++
				}
				.if {
					s.comptime.if_expr++
				}
				.sizeof {
					s.comptime.sizeof_expr++
				}
				.offsetof {
					s.comptime.offsetof_expr++
				}
				.system_library {
					s.comptime.system_library_expr++
				}
				.library {
					s.comptime.library_expr++
				}
				.typeof {
					s.comptime.typeof_expr++
				}
				else {}
			}
			if expr.expr != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(expr.expr)))
			}
		}
		ast.BasicLitExpr, ast.IdentExpr, ast.ErrorExpr, ast.NilExpr {}
		ast.StringInterLitExpr {
			s.desugar.string_inter_expr++
			for eid in expr.expr_ids {
				s.add(stats_expr(code_ast, code_ast.expr(eid)))
			}
		}
		ast.CompTimeConstExpr {
			s.comptime.const_expr++
		}
		ast.UnionOrStructInitExpr {
			for kv_pairs in expr.fields {
				s.add(stats_expr(code_ast, code_ast.expr(kv_pairs.value)))
			}
		}
		ast.FnExpr {
			s.add(stats_stmt(code_ast, code_ast.stmt(expr.body)))
			if expr.modify_body != ast.c_nothing {
				s.add(stats_stmt(code_ast, code_ast.stmt(expr.modify_body)))
			}
		}
		ast.InfixExpr {
			if expr.operator.kind in [.key_in, .not_in]! {
				s.desugar.in_expr++
			}
			s.add(stats_expr(code_ast, code_ast.expr(expr.left)))
			s.add(stats_expr(code_ast, code_ast.expr(expr.right)))
		}
		ast.CallExpr {
			s.add(stats_expr(code_ast, code_ast.expr(expr.callee)))
			for arg in expr.args {
				s.add(stats_expr(code_ast, code_ast.expr(arg)))
			}
			if expr.or_block != ast.c_nothing {
				s.add(stats_stmt(code_ast, code_ast.stmt(expr.or_block)))
			}
		}
		ast.MemberExpr {
			if expr.dyn_ident != ast.c_nothing {
				s.comptime.dyn_member_expr++
				s.add(stats_expr(code_ast, code_ast.expr(expr.dyn_ident)))
			}
			s.add(stats_expr(code_ast, code_ast.expr(expr.left)))
		}
		ast.AssignExpr {
			s.add(stats_expr(code_ast, code_ast.expr(expr.left)))
			s.add(stats_expr(code_ast, code_ast.expr(expr.right)))
		}
		ast.PrefixExpr {
			if expr.operator.kind == .amp && code_ast.expr(expr.right) is ast.UnionOrStructInitExpr {
				s.desugar.heap_init_expr++
			}
			s.add(stats_expr(code_ast, code_ast.expr(expr.right)))
		}
		ast.IfExpr {
			if expr.match_expr != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(expr.match_expr)))
			}
			s.add(stats_expr(code_ast, code_ast.expr(expr.cond)))
			s.add(stats_stmt(code_ast, code_ast.stmt(expr.body)))
			for el in expr.elseif {
				s.add(stats_expr(code_ast, code_ast.expr(el.cond)))
				s.add(stats_stmt(code_ast, code_ast.stmt(el.body)))
			}
			if expr.else != ast.c_nothing {
				s.add(stats_stmt(code_ast, code_ast.stmt(expr.else)))
			}
		}
		ast.ArrayInitExpr {
			if !expr.is_fixed {
				s.desugar.array_init_expr++
			}
			for e in expr.exprs {
				s.add(stats_expr(code_ast, code_ast.expr(e)))
			}
			for child in [expr.init, expr.cap, expr.len, expr.allocator]! {
				if child != ast.c_nothing {
					s.add(stats_expr(code_ast, code_ast.expr(child)))
				}
			}
		}
		ast.MapInitExpr {
			s.desugar.map_init_expr++
			for kv in expr.kv_exprs {
				s.add(stats_expr(code_ast, code_ast.expr(kv.key)))
				s.add(stats_expr(code_ast, code_ast.expr(kv.value)))
			}
			if expr.allocator != ast.c_nothing {
				s.add(stats_expr(code_ast, code_ast.expr(expr.allocator)))
			}
		}
		ast.IndexExpr {
			s.add(stats_expr(code_ast, code_ast.expr(expr.left)))
			s.add(stats_expr(code_ast, code_ast.expr(expr.index)))
			if expr.or_block != ast.c_nothing {
				s.desugar.index_or_expr++
				s.add(stats_stmt(code_ast, code_ast.stmt(expr.or_block)))
			}
		}
		ast.GroupExpr {
			s.add(stats_expr(code_ast, code_ast.expr(expr.expr)))
		}
		ast.CastExpr {
			s.add(stats_expr(code_ast, code_ast.expr(expr.expr)))
		}
		ast.EnumValueExpr {
			s.desugar.enum_value_expr++
		}
		ast.ContextExpr, ast.MarkExpr, ast.ChanExpr {}
	}
	return s
}
