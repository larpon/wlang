// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// Port of the host's `cat/gen_enum_cast.v`.
$import mem
$import strings
$import w
$import w.ast

c_enum_cast_fn_prefix :: '__enum_from_int_'

fn enum_cast_fn_ident(enum_ident string, a mem.Allocator) string {
	return '${c_enum_cast_fn_prefix}${enum_ident}'@(a)
}

// enum_top_level_decl_idents returns identifiers of top-level enums declared in `body`.
fn (c &Cat) enum_top_level_decl_idents(code_ast &ast.Ast, body []ast.StmtId) #[string]bool {
	idents := #[string]bool{@allocator: c.allocator}
	for _, sid in body {
		stmt := code_ast.stmt(sid)
		if stmt.kind == .enum_decl {
			idents[code_ast.enum_decl_data(stmt).ident] = true
		}
	}
	return idents
}

// collect_enum_cast_sites returns the idents of enums declared in `code_ast` that are used as `<Enum>(<expr>)` casts in `code_ast`.
fn (c &Cat) collect_enum_cast_sites(code_ast &ast.Ast, own #[string]bool) #[string]bool {
	sites := #[string]bool{@allocator: c.allocator}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .call {
			continue
		}
		callee := code_ast.expr(expr.data.call.left)
		if callee.kind == .ident && callee.data.ident.value in own {
			sites[callee.data.ident.value] = true
		}
	}
	return sites
}

// gen_enum_cast_fn_w_source generates the W source of the `__enum_from_int_<Enum>` function for `decl`.
fn (c &Cat) gen_enum_cast_fn_w_source(bld &strings.Builder, ed &ast.EnumDeclData) {
	ident := ed.ident
	pub_prefix := if ed.is_pub { w.c_pub_decl_prefix } else { '' }
	bld.write_string(pub_prefix)
	bld.write_string('fn ')
	bld.write_string(c_enum_cast_fn_prefix)
	bld.write_string(ident)
	bld.write_string('(__v i64) ')
	bld.write_string(ident)
	bld.writeln(' {')
	for _, f in ed.enum_fields {
		bld.write_string('  if __v == i64(')
		write_enum_value(bld, ident, f.ident)
		bld.write_string(') { return ')
		write_enum_value(bld, ident, f.ident)
		bld.writeln(' }')
	}
	bld.write_string("  panic('invalid value for enum ")
	bld.write_string(ident)
	bld.writeln(" cast')")
	bld.writeln('}')
}

// write_enum_value writes `<enum_ident>.<field>` to `bld`.
fn write_enum_value(bld &strings.Builder, enum_ident string, field string) {
	bld.write_string(enum_ident)
	bld.write_byte(`.`)
	bld.write_string(field)
}

fn (c &Cat) gen_enum_cast_decls_w_source(bld &strings.Builder, code_ast &ast.Ast, body []ast.StmtId, scope_id string, enums #[string]bool) {
	for _, sid in body {
		stmt := code_ast.stmt(sid)
		if stmt.kind != .enum_decl {
			continue
		}
		if !(code_ast.enum_decl_data(stmt).ident in enums) {
			continue
		}
		cast_fn := enum_cast_fn_ident(code_ast.enum_decl_data(stmt).ident, c.allocator)
		generated := c.has_generated_fn(cast_fn, scope_id)
		c.allocator.free(cast_fn.str)
		if generated {
			continue
		}
		c.gen_enum_cast_fn_w_source(bld, code_ast.enum_decl_data(stmt))
	}
}

// comptime_generate_enum_cast_fns generates *throwaway* enum cast functions for comptime AST.
fn (c &Cat) comptime_generate_enum_cast_fns(code_ast &ast.Ast) []ast.StmtId {
	saved_rewrite := c.rewrite_state.is_comptime_compile
	c.rewrite_state.is_comptime_compile = true
	ids := c.generate_enum_cast_fns(code_ast)
	c.rewrite_state.is_comptime_compile = saved_rewrite
	for _, id in ids {
		stmt := code_ast.stmt(id)
		if stmt.kind == .decl {
			c.comptime_only_fns[c.facts.intern_copy(stmt.data.decl.ident)] = true
		}
	}
	return ids
}

// map_init_key_ident returns the key type ident of `m`, inferred from its first key for a `#{k: v}` literal.
fn (c &Cat) map_init_key_ident(code_ast &ast.Ast, m ast.MapInitData) string {
	if !c.types_reg.is_unknown(m.key_tid) || m.kvs.len == 0 {
		return c.types_reg.bare_ident(m.key_tid)
	}
	key_id := m.kvs[0].key
	scope_id := c.expr_scope_id(code_ast, key_id) or { code_ast.scope_id }
	t := c.infer.infer_type_from_expr(code_ast, scope_id, key_id) or { return '' }
	return c.types_reg.bare_ident(t)
}

// generate_enum_cast_fns generates `__enum_from_int_<Enum>` functions for every enum in `code_ast` that casts to an integer.
// generate_enum_cast_fns returns the merged statement ids.
fn (c &Cat) generate_enum_cast_fns(code_ast &ast.Ast) []ast.StmtId {
	own := c.enum_top_level_decl_idents(code_ast, code_ast.body)
	enums := if code_ast.kind == .module {
		c.enum_top_level_decl_idents(code_ast, code_ast.body)
	} else {
		c.collect_enum_cast_sites(code_ast, own)
	}
	defer {
		own.free()
		enums.free()
	}
	for i := 1; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		if e.kind != .map_init {
			continue
		}
		key_ident := c.map_init_key_ident(code_ast, e.data.map_ini)
		if key_ident in own {
			enums[key_ident] = true
		}
	}
	if enums.len == 0 {
		return []int{@allocator: c.allocator}
	}
	bld := strings.new_builder(256, c.allocator)
	defer {
		bld.free()
	}
	c.gen_enum_cast_decls_w_source(bld, code_ast, code_ast.body, code_ast.scope_id, enums)
	source := bld.clone(c.allocator)
	defer {
		c.allocator.free(source.str)
	}
	if int(source.len) == 0 {
		return []int{@allocator: c.allocator}
	}
	ids := c.lex_parse_and_merge(code_ast, w.Input{source: source, type: .code},
		reset_key:  code_ast.scope_id
		label:      '<W auto generated enum cast functions>'
		copy_facts: true
	)
	new_body := []ast.StmtId{cap: ids.len + code_ast.body.len, @allocator: code_ast.allocator}
	for _, id in ids {
		new_body << id
	}
	for _, id in code_ast.body {
		new_body << id
	}
	code_ast.body.free()
	code_ast.body = new_body
	c.resolve_types_stmts(code_ast, ids, code_ast.scope_id)
	return ids
}
