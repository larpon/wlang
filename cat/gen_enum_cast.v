// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

import w
import w.ast
import w.facts as _ { ScopeKey }
import strings

const c_enum_cast_fn_prefix = '__enum_from_int_'

fn enum_cast_fn_ident(enum_ident string) string {
	return '${c_enum_cast_fn_prefix}${enum_ident}'
}

// enum_top_level_decl_idents returns identifiers of top-level enums declared in `code_ast`.
fn enum_top_level_decl_idents(code_ast &ast.AST) map[string]bool {
	mut idents := map[string]bool{}
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt is ast.EnumDeclStmt {
			idents[stmt.ident] = true
		}
	}
	return idents
}

// collect_enum_cast_sites returns the idents of enums declared in `code_ast` that are used as `<Enum>(<expr>)` casts in `code_ast`.
fn collect_enum_cast_sites(code_ast &ast.AST) map[string]bool {
	own := enum_top_level_decl_idents(code_ast)
	mut sites := map[string]bool{}
	for i := 1; i < code_ast.exprs.len; i++ {
		expr := code_ast.exprs[i]
		if expr !is ast.CallExpr {
			continue
		}
		call := expr as ast.CallExpr
		callee := code_ast.expr(call.callee)
		if callee is ast.IdentExpr {
			if callee.value in own {
				sites[callee.value] = true
			}
		}
	}
	return sites
}

// gen_enum_cast_fn_w_source generates the W source of the `__enum_from_int_<Enum>` function for `decl`.
fn gen_enum_cast_fn_w_source(mut sb strings.Builder, decl ast.EnumDeclStmt) {
	pub_prefix := if decl.is_pub { w.c_pub_decl_prefix } else { '' }
	sb.write_string('${pub_prefix}fn ${enum_cast_fn_ident(decl.ident)}(__v i64) ${decl.ident} {\n')
	for f in decl.fields {
		sb.write_string('  if __v == i64(${decl.ident}.${f.ident}) { return ${decl.ident}.${f.ident} }\n')
	}
	sb.write_string("  panic('invalid value for enum ${decl.ident} cast')\n}\n")
}

fn (mut c Cat) gen_enum_cast_decls_w_source(mut sb strings.Builder, code_ast &ast.AST, enums map[string]bool) {
	scope_key := ScopeKey.from_id(code_ast.scope_id)
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt is ast.EnumDeclStmt {
			if stmt.ident in enums && !c.has_generated_fn(enum_cast_fn_ident(stmt.ident), scope_key) {
				gen_enum_cast_fn_w_source(mut sb, stmt)
			}
		}
	}
}

// comptime_generate_enum_cast_fns generates *throwaway* enum cast functions for comptime AST.
fn (mut c Cat) comptime_generate_enum_cast_fns(mut code_ast ast.AST) ![]ast.StmtId {
	saved_rewrite := c.rewrite.is_comptime_compile
	defer {
		c.rewrite.is_comptime_compile = saved_rewrite
	}
	c.rewrite.is_comptime_compile = true
	ids := c.generate_enum_cast_fns(mut code_ast)!
	for id in ids {
		stmt := code_ast.stmt(id)
		if stmt is ast.DeclStmt {
			c.comptime_only_fns[stmt.ident] = true
		}
	}
	return ids
}

// map_init_key_ident returns the key type ident of `e`, inferred from its first key for a `#{k: v}` literal.
fn (c &Cat) map_init_key_ident(code_ast &ast.AST, e ast.MapInitExpr) string {
	if !e.key_type.is_unknown() || e.kv_exprs.len == 0 {
		return e.key_type.ident()
	}
	key_id := e.kv_exprs[0].key
	key := ScopeKey.from_id(c.expr_scope_id(code_ast, key_id) or { code_ast.scope_id })
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(key_id)) or { return '' }
	return t.ident()
}

// generate_enum_cast_fns generates `__enum_from_int_<Enum>` functions for every enum in `code_ast` that casts to an integer.
// generate_enum_cast_fns returns the merged statement ids.
fn (mut c Cat) generate_enum_cast_fns(mut code_ast ast.AST) ![]ast.StmtId {
	mut enums := if code_ast.type == .module {
		enum_top_level_decl_idents(code_ast)
	} else {
		collect_enum_cast_sites(code_ast)
	}
	own := enum_top_level_decl_idents(code_ast)
	for i := 1; i < code_ast.exprs.len; i++ {
		e := code_ast.exprs[i]
		if e is ast.MapInitExpr {
			key_ident := c.map_init_key_ident(code_ast, e)
			if key_ident in own {
				enums[key_ident] = true
			}
		}
	}
	if enums.len == 0 {
		return []
	}

	mut sb := strings.new_builder(256)
	defer { unsafe { sb.free() } }
	c.gen_enum_cast_decls_w_source(mut sb, code_ast, enums)
	source := sb.str()
	if source.trim_space() == '' {
		return []
	}
	ids := c.lex_parse_and_merge(mut code_ast, w.Input{
		source: source
		type:   .code
	},
		reset_key:  ScopeKey.from_id(code_ast.scope_id)
		label:      '<W auto generated enum cast functions>'
		copy_facts: true
	)!
	mut new_body := ids.clone()
	new_body << code_ast.body
	code_ast.body = new_body
	return ids
}
