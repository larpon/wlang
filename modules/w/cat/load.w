// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w
$import w.ast
$import w.exe
$import w.facts
$import w.lexer
$import w.parser
$import w.token

c_test_module_alias :: 'test' // alias of `w.test` in a test file

$if @d.time_cat || @d.time_all {
	$import time
}

@[params]
pub struct PreParseConfig {
	include_builtin bool
}

// pre_parse finds the W root and prepares loading before the program is parsed.
pub fn (c &Cat) pre_parse(config PreParseConfig) ! {
	c.w_root = exe.root(allocator: c.allocator) or { return error('could not find the W root: ${err.msg()}'@error) }
	c.is_builtin_loaded = !config.include_builtin
}

// load_program loads the builtin prelude and all imports of the program.
fn (c &Cat) load_program() ! {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			c.trace_time('load', sw.elapsed().nanoseconds())
			c.trace_time('load: lex', c.lex_time_ns)
			c.trace_time('load: parse', c.parse_time_ns)
		}
	}
	a := c.program.code_ast
	user_stmts := a.body.clone(c.allocator)
	a.body.clear()
	out := []ast.StmtId{cap: int(user_stmts.len) + 512, @allocator: a.allocator}
	// type declarations of the prelude go to their own `builtin` module, emitted before all modules
	c.builtin_types = ast.new_ast(a.base_allocator)
	c.builtin_types.kind = .module
	c.builtin_types.scope_id = w.c_builtin_scope
	c.facts.modules[w.c_builtin_ident] = facts.ModuleAst{
		code_ast: c.builtin_types
	}
	if !c.is_builtin_loaded {
		c.is_builtin_loaded = true
		path := os.join_path(c.w_root, 'modules', 'builtin', 'builtin.w', c.allocator)
		stmts := c.parse_file(a, path, w.c_global_ident)!
		c.expand_top(c.program, w.c_global_ident, stmts, &out)
	}
	c.builtin_stmt_count = out.len
	if c.facts.code.is_test {
		c.import_module(c.program.scope_id, ast.ImportData{path: 'w.test', alias_name: c_test_module_alias}, w.Pos{})
	}
	c.expand_top(c.program, c.program.scope_id, user_stmts, &out)
	// implicit imports of code the parser desugared
	if c.facts.code.has_spawn {
		c.import_module(w.c_global_ident, ast.ImportData{path: w.c_async_module, alias_name: w.c_async_module}, w.Pos{})
	}
	if c.facts.code.has_chan {
		c.import_module(w.c_global_ident, ast.ImportData{path: w.c_sync_import, alias_name: w.c_sync_module}, w.Pos{})
		c.import_module(w.c_global_ident, ast.ImportData{path: w.c_async_module, alias_name: w.c_async_module}, w.Pos{})
	}
	a.body.free()
	a.body = out
	user_stmts.free()
}

// parse_file parses file `path` into `a` with scope `scope_id` and returns its top-level statements.
fn (c &Cat) parse_file(a &ast.Ast, path string, scope_id string) ![]ast.StmtId {
	input := w.Input{
		source: path
		type:   .file
	}
	return c.parse_input(a, input, scope_id)
}

// parse_input parses `input` into `a` with scope `scope_id` and returns its top-level statements without
// adding them to `a.body`.
fn (c &Cat) parse_input(a &ast.Ast, input w.Input, scope_id string) ![]ast.StmtId {
	allocator := c.allocator
	errors_before :: c.program.code_ast.errors.len
	source :: input.to(.buffer_u8, a.allocator) or {
		return error('could not read `${input.source}`: ${err.msg()}'@error)
	}
	input_id := c.facts.register_input(input)
	c.input_scopes[input_id] = scope_id
	saved_key := c.facts.cur_scope_id()
	saved_scope :: a.scope_id
	c.facts.set_key(scope_id)
	$if @d.time_cat || @d.time_all {
		sw_lex := time.new_stopwatch()
	}

	// tokens are freed after parsing, so the next file reuses their memory
	tokens_allocator := mem.default_allocator()
	token_lexer := lexer.make(input_id: input_id, buffer: source.buffer_u8, wtrace: c.wtrace, allocator: tokens_allocator)
	tokens := token_lexer.lex_all()
	$if @d.time_cat || @d.time_all {
		c.lex_time_ns += sw_lex.elapsed().nanoseconds()
	}
	if token_lexer.errors.len > 0 {
		for werror in token_lexer.errors {
			c.push_error(werror)
		}
		tokens.free()
		token_lexer.free()
		c.facts.set_key(saved_key)
		return error('lexing `${input.source}` failed'@error)
	}
	token_lexer.free()
	start := int(a.body.len)
	$if @d.time_cat || @d.time_all {
		sw_parse := time.new_stopwatch()
	}

	// reserve node capacity
	a.exprs.ensure_cap(int(a.exprs.len) + int(tokens.len) * 9 / 16)
	a.stmts.ensure_cap(int(a.stmts.len) + int(tokens.len) * 3 / 16)
	file_parser := parser.make(wtrace: c.wtrace, tokens: tokens, code_ast: a, types_reg: c.ts, facts: c.facts, allocator: allocator)
	file_parser.parse()
	$if @d.time_cat || @d.time_all {
		c.parse_time_ns += sw_parse.elapsed().nanoseconds()
	}
	for werror in file_parser.errors {
		c.push_error(werror)
	}
	file_parser.free()
	token.free_lexemes(tokens, source.buffer_u8, tokens_allocator)
	tokens.free()
	c.facts.set_key(saved_key)
	a.scope_id = saved_scope
	stmts := []ast.StmtId{cap: int(a.body.len) - start, @allocator: allocator}
	for i := start; i < int(a.body.len); i++ {
		stmts << a.body[i]
	}
	a.body.trim(start)
	if a.errors.len > 0 && a != c.program.code_ast {
		for werror in a.errors {
			c.push_error(werror)
		}
		a.errors.clear()
	}
	if c.program.code_ast.errors.len > errors_before {
		return error('parsing `${input.source}` failed'@error)
	}
	return stmts
}

// push_error adds lexer or parser error `werror` to the program AST
fn (c &Cat) push_error(werror w.WError) {
	c.has_errors = true
	c.program.code_ast.errors << werror
}

fn (c &Cat) expand_top(unit &Unit, scope_id string, stmts []ast.StmtId, out &[]ast.StmtId) {
	a := unit.code_ast
	for sid in stmts {
		st := a.stmt(sid)
		match st.kind {
			.comptime_stmt {
				comptime_data :: st.data.ct
				match comptime_data.ct_ident {
					.import {
						c.import_module(scope_id, a.stmt(comptime_data.stmt_body).data.import, st.pos)
					}
					.if {
						if c.has_run_const(unit, scope_id, a.expr(a.stmt(comptime_data.stmt_body).data.es.expr).data.if.cond) {
							out << sid
							continue
						}
						if_id := a.stmt(comptime_data.stmt_body).data.es.expr
						taken := c.comptime_if_branch(unit, scope_id, if_id) or { ast.c_nothing }
						a.delete_comptime_if(if_id, taken)
						if taken != ast.c_nothing {
							inner := a.stmt(taken).data.block.body.clone(c.allocator)
							c.move_decls_to_scope(a, inner, a.stmt(taken).data.block.scope_id, scope_id)
							for inner_sid in inner {
								unit.comptime_if_stmts[int(inner_sid)] = true
							}
							c.expand_top(unit, scope_id, inner, out)
							inner.free()
						}
					}
					.load, .code {
						loaded := c.load_source(unit, scope_id, a.stmt(comptime_data.stmt_body).data.es.expr, comptime_data.ct_ident) or {
							c.error(err.msg(), st.pos)
							continue
						}
						c.expand_top(unit, scope_id, loaded, out)
						loaded.free()
					}
					.println, .print, .eprintln, .eprint, .error {
						if c.has_run_const(unit, scope_id, a.stmt(comptime_data.stmt_body).data.es.expr) {
							out << sid
							continue
						}
						c.comptime_print(unit, scope_id, comptime_data.ct_ident, a.stmt(comptime_data.stmt_body).data.es.expr, st.pos)
						a.delete_stmt(comptime_data.stmt_body)
					}
					else {
						out << sid
					}
				}
			}
			.block {
				if st.data.block.is_scoped {
					out << sid
				} else {
					inner := st.data.block.body.clone(c.allocator)
					c.expand_top(unit, scope_id, inner, out)
					inner.free()
				}
			}
			.semicolon {}
			.c_block {
				c.add_c_block_flags(st)
			}
			.decl {
				c.inline_comptime_if_fn(unit, scope_id, sid)
				st = a.stmt(sid)
				if st.data.decl.hints.has(.const) && st.data.decl.value != ast.c_nothing {
					unit.comptime_consts[st.data.decl.ident] = st.data.decl.value
				} else if st.data.decl.value != ast.c_nothing {
					unit.comptime_vars[st.data.decl.ident] = st.data.decl.value
				}
				out << sid
			}
			else {
				out << sid
			}
		}
	}
}

// add_c_block_flags adds entries of `$c <lib> { ... }` block `st` *once* to `facts.c_flags`.
fn (c &Cat) add_c_block_flags(st ast.Stmt) {
	if st.data.cblock.is_test {
		panic('(${@code.file}:${@code.line}) unexpected `\$test` block. Only fmt should keep this')
	}
	// `$T` fn instances and `$for` iterations check copies of a block
	for pos in c.added_c_blocks {
		if pos.input_id == st.pos.input_id && pos.index == st.pos.index {
			return
		}
	}
	c.added_c_blocks << st.pos
	for entry in st.data.cblock.entries {
		c.facts.add_c_flag(entry.kind, st.data.cblock.lib, entry.text, st.pos)
	}
}

fn (c &Cat) move_decls_to_scope(a &ast.Ast, stmts []ast.StmtId, from string, to string) {
	for sid in stmts {
		stmt := a.stmt_ref(sid)
		match stmt.kind {
			.decl {
				if stmt.data.decl.scope_id == from {
					stmt.data.decl.scope_id = to
				}
				if stmt.data.decl.value != ast.c_nothing && a.expr_kind(stmt.data.decl.value) == .fn_expr {
					fn_data := a.fn_data(a.expr(stmt.data.decl.value))
					if fn_data.scope_id == from {
						fn_data.scope_id = to
					}
				}
			}
			.struct_decl {
				struct_data := a.struct_decl_data(a.stmt(sid))
				if struct_data.scope_id == from {
					struct_data.scope_id = to
				}
			}
			.enum_decl {
				enum_data := a.enum_decl_data(a.stmt(sid))
				if enum_data.scope_id == from {
					enum_data.scope_id = to
				}
			}
			.alias_decl {
				if stmt.data.alias_decl.scope_id == from {
					stmt.data.alias_decl.scope_id = to
				}
			}
			.block {
				if !stmt.data.block.is_scoped {
					c.move_decls_to_scope(a, stmt.data.block.body, from, to)
				}
			}
			.error_stmt, .assert_stmt, .print_stmt, .expr_stmt, .for_stmt, .break_stmt, .continue_stmt, .return_stmt, .semicolon, .comptime_stmt, .context_push, .defer_stmt, .c_block {}
			else {
				panic('(${@code.file}:${@code.line}) unexpected statement kind `${stmt.kind}` in a top level `\$if`')
			}
		}
	}
}

fn (c &Cat) load_source(unit &Unit, scope_id string, expr ast.ExprId, kind ast.CompileTimeIdent) ![]ast.StmtId {
	a := unit.code_ast
	e :: a.expr(expr)
	value := c.comptime_string(unit, scope_id, expr) or {
		return error('`\$${ast.ct_ident_name(kind)}` expects a constant string'@error)
	}
	if kind == .code {
		return c.parse_input(a, w.Input{source: value, type: .code}, scope_id)
	}
	path := value
	if !os.is_abs_path(path) {
		path = os.join_path(c.facts.code_dir(e.pos.input_id), path, c.allocator)
	}
	return c.parse_file(a, path, scope_id)
}

// import_module loads the module of `import_data`.
fn (c &Cat) import_module(scope_id string, import_data ast.ImportData, pos w.Pos) {
	allocator := c.allocator
	file := ''
	key := ''
	if import_data.is_file_path {
		dir := import_data.path
		if !os.is_abs_path(dir) {
			dir = os.join_path(c.facts.code_dir(pos.input_id), dir, allocator)
		}
		dir = os.real_path(dir, allocator)
		if dir.ends_with('.w') {
			file = dir
			key = os.file_name(dir, allocator).all_before_last('.w', allocator)
		} else {
			key = os.file_name(dir, allocator)
			file = os.join_path(dir, '${key}.w'@(allocator), allocator)
		}
	} else {
		key = import_data.path.all_after_last('.', allocator)
		file = c.module_file(import_data.path)
	}
	// module key is used in `facts` and the trees so it should outlive the CAT
	key = c.facts.intern_copy(c.module_key_for(key, file))
	if key in c.loading_keys {
		c.error('cyclic \$import: circular dependency detected at: global.${key}'@error, pos)
		return
	}
	c.facts.add_module_alias(scope_id, import_data.alias_name, key)
	if pos.input_id !in c.input_imports {
		c.input_imports[pos.input_id] = #[string]bool{@allocator: allocator}
	}
	c.input_imports[pos.input_id][import_data.alias_name] = true
	if import_data.alias_name != w.c_builtin_ident {
		c.file_imports << FileImport{
			path:          import_data.path
			is_referenced: import_data.is_referenced
			pos:           pos
		}
	}
	if key !in c.import_positions {
		c.import_positions[key] = ImportPos{
			path:         "'${import_data.path}'"@(allocator)
			is_file_path: import_data.is_file_path
			pos:          pos
		}
	}
	if key in c.unit_index_by_key || key in c.failed_module_keys {
		return
	}
	if !os.is_file(file) {
		c.error('could not find module `${import_data.path}` (`${file}` does not exist)'@error, pos)
		return
	}
	c.loading_keys[key] = true
	module_scope := c.facts.intern('global.${key}'@(c.facts.allocator))
	module_ast := ast.new_ast(c.program.code_ast.base_allocator)
	module_ast.kind = .module
	module_ast.scope_id = module_scope
	unit := c.new_unit(module_ast, key, module_scope)
	c.module_files[key] = file
	if c.collect_meta {
		c.meta.modules << file
	}
	stmts := c.parse_file(module_ast, file, module_scope) or {
		c.loading_keys.delete(key)
		c.failed_module_keys[key] = true
		return
	}
	out := []ast.StmtId{cap: int(stmts.len), @allocator: module_ast.allocator}
	c.expand_top(unit, module_scope, stmts, &out)
	stmts.free()
	module_ast.body.free()
	module_ast.body = out
	c.loading_keys.delete(key)
	c.unit_index_by_key[key] = int(c.units.len)
	c.units << unit
	c.facts.modules[key] = facts.ModuleAst{
		alias_name: key
		code_ast:   module_ast
	}
}

// module_file returns the file of module `path` like `w.cat` below `modules/`.
fn (c &Cat) module_file(path string) string {
	name :: path.all_after_last('.', c.allocator)
	dir := path.replace('.', os.c_path_separator, c.allocator)
	return os.join_path(c.w_root, 'modules', dir, '${name}.w'@(c.allocator), c.allocator)
}

// module_key_for returns the key of module `file`, `name` with a number suffix if another file uses `name`.
fn (c &Cat) module_key_for(name string, file string) string {
	key := name
	suffix := 1
	for (key in c.module_files) && c.module_files[key] != file {
		suffix++
		key = '${name}_${suffix}'@(c.allocator)
	}
	return key
}

// require_module loads module `path` with global alias `alias_name` while checking, e.g. `cmp` for rewriting `==` of aggregates.
fn (c &Cat) require_module(path string, alias_name string) {
	key := c.facts.intern_copy(c.module_key_for(path.all_after_last('.', c.allocator), c.module_file(path)))
	if key in c.unit_index_by_key {
		c.facts.add_module_alias(w.c_global_ident, alias_name, key)
		return
	}
	units_before := c.units.len
	c.import_module(w.c_global_ident, ast.ImportData{path: path, alias_name: alias_name}, w.Pos{})
	for i := int(units_before); i < int(c.units.len); i++ {
		c.declare_types(c.units[i])
	}
	for i := int(units_before); i < int(c.units.len); i++ {
		c.resolve_type_decls(c.units[i])
	}
	for i := int(units_before); i < int(c.units.len); i++ {
		c.declare_values(c.units[i])
	}
	c.refresh_ref_copies()
}

// inline_comptime_if_fn turns `f :: $if ... { fn (...) { ... } } $else { ... }` into a declaration of fn `f`
fn (c &Cat) inline_comptime_if_fn(unit &Unit, scope_id string, sid ast.StmtId) {
	a := unit.code_ast
	decl :: a.stmt(sid).data.decl
	if decl.value == ast.c_nothing || a.expr_kind(decl.value) != .comptime_expr {
		return
	}
	value_expr :: a.expr(decl.value)
	if value_expr.data.ct.ct_ident != .if {
		return
	}
	body := c.comptime_if_branch(unit, scope_id, value_expr.data.ct.left) or { return }
	body = c.comptime_taken_block(unit, body)
	fn_id := c.comptime_block_value(unit, scope_id, body)
	c.comptime_block_locals.clear()
	if fn_id == ast.c_nothing || a.expr_kind(fn_id) != .fn_expr || !a.fn_data(a.expr(fn_id)).is_anonymous {
		return
	}
	a.move_comptime_if_value(fn_id, decl.value)
	fn_data := a.fn_data(a.expr(decl.value))
	fn_data.value = decl.ident
	fn_data.is_anonymous = false
	fn_data.scope_id = decl.scope_id
}

// comptime_block_value runs declarations, assignments and nested `$if`s of `$if` branch `body` at compile time
// and returns its last expression unevaluated, or `c_nothing` if it can not.
fn (c &Cat) comptime_block_value(unit &Unit, scope_id string, body ast.StmtId) ast.ExprId {
	a := unit.code_ast
	if a.stmt_kind(body) != .block {
		return ast.c_nothing
	}
	stmts :: a.stmt(body).data.block.body
	for i, sid in stmts {
		st :: a.stmt(sid)
		is_last :: i == stmts.len - 1
		match st.kind {
			.decl {
				decl :: st.data.decl
				if is_last {
					return decl.value
				}
				value := c.make_comptime_value_eval(unit, scope_id, decl.value, false) or { return ast.c_nothing }
				c.comptime_block_locals[decl.ident] = c.comptime_value_expr(a, value, st.pos)
			}
			.expr_stmt {
				id := st.data.es.expr
				if is_last {
					return id
				}
				e :: a.expr(id)
				if e.kind != .assign || a.expr_kind(e.data.infix.left) != .ident {
					return ast.c_nothing
				}
				name :: a.expr(e.data.infix.left).data.ident.value
				if name !in c.comptime_block_locals {
					return ast.c_nothing
				}
				value := c.make_comptime_value_eval(unit, scope_id, e.data.infix.right, false) or { return ast.c_nothing }
				c.comptime_block_locals[name] = c.comptime_value_expr(a, value, st.pos)
			}
			.comptime_stmt {
				comptime_data :: st.data.ct
				if comptime_data.ct_ident != .if || !is_last {
					return ast.c_nothing
				}
				inner := c.comptime_if_branch(unit, scope_id, a.stmt(comptime_data.stmt_body).data.es.expr) or { return ast.c_nothing }
				return c.comptime_block_value(unit, scope_id, inner)
			}
			else {
				return ast.c_nothing
			}
		}
	}
	return ast.c_nothing
}

// comptime_value_expr returns a literal of compile time value `value` in `a`.
fn (c &Cat) comptime_value_expr(a &ast.Ast, value ComptimeValue, pos w.Pos) ast.ExprId {
	kind := match value.kind {
		.bool { ast.BasicLitKind.bool }
		.int { .integer }
		.float { .float }
		else { .string }
	}
	return a.make_expr(ast.Expr{
		kind: .basic_lit
		pos:  pos
		data: ast.ExprData{lit: ast.BasicLitData{lit_kind: kind, value: c.comptime_value_string(value)}}
	})
}
