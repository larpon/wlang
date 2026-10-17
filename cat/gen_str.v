// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cat

// Generation of magic `str()` methods
import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }
import strings

$if time_cat ? || time_all ? {
	import time
}

const c_ptr_str_prefix = '__wstr_ptr_'

const c_ptr_str_fn = 'ptr_str'

const c_gen_recv = 'it'

// TODO: really? Another separate list... *sigh*
const c_str_elem_primitives = ['int', 'i8', 'i16', 'i32', 'i64', 'isize', 'u8', 'u16', 'u32', 'u64',
	'usize', 'char', 'bool', 'f32', 'f64']!

fn (mut c Cat) rewrite_print_calls(mut code_ast ast.AST) {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	original_len := code_ast.exprs.len
	for i in 0 .. original_len {
		expr := code_ast.expr(ast.ExprId(i))
		if expr !is ast.CallExpr {
			continue
		}
		call := expr as ast.CallExpr
		if call.args.len != 1 {
			continue
		}
		callee := code_ast.expr(call.callee)
		if callee !is ast.IdentExpr {
			continue
		}
		ident_callee := callee as ast.IdentExpr
		if ident_callee.value !in w.print_identifiers {
			continue
		}
		arg_id := call.args[0]

		arg_scope := c.expr_scope_id(code_ast, arg_id) or { call.scope_id }
		new_arg := c.stringify_expr(mut code_ast, arg_id, arg_scope, call.pos)
		if new_arg == arg_id {
			continue // already a string
		}
		code_ast.set_expr(ast.ExprId(i), ast.CallExpr{
			...call
			args: [new_arg]
		})
		c.facts.code.has_context = true
	}
}

// w_fn_signature return the string representation of a function value, e.g. `fn (int, string) bool`.
fn w_fn_signature(ft types.FnType) string {
	mut sb := strings.new_builder(32)
	defer { unsafe { sb.free() } }
	sb.write_string('fn (')
	for i, param in ft.params {
		sb.write_string(param.type.ident(ptr: false))
		if i < ft.params.len - 1 {
			sb.write_string(', ')
		}
	}
	sb.write_string(')')
	if rt := ft.return_type.get() {
		if !rt.is_void() {
			sb.write_string(' ${rt.ident(ptr: false)}')
		}
	}
	return sb.str()
}

// stringify_expr returns an expression that converts `arg_id` to a `string`.
// TODO: these string outputs are not set in stone yet...
fn (mut c Cat) stringify_expr(mut code_ast ast.AST, arg_id ast.ExprId, arg_scope string, pos w.Pos) ast.ExprId {
	arg_expr := code_ast.expr(arg_id)
	if arg_expr is ast.ErrorExpr {
		return arg_id // leave errors
	}
	key := ScopeKey.from_id(arg_scope)
	if arg_type := c.infer_type_from_expr(code_ast, key, arg_expr) {
		kept_alias := c.facts.resolve_type(arg_type, key, ptr: false)
		if !kept_alias.is_ref() && kept_alias is types.Alias {
			// alias methods with `@[shadow]` (e.g. `rune.str()`) take precedence over type under the alias
			if alias_scope_id := c.facts.scope_id_of(types.Type(kept_alias), key) {
				if c.verify_str_method(alias_scope_id) != none {
					member := ast_member(mut code_ast, arg_id, w.c_str_method, arg_scope,
						pos)
					return ast_call(mut code_ast, member, [arg_id,
						c.ctx_allocator_expr(mut code_ast, arg_scope, pos)], arg_scope,
						pos)
				}
			}
		}
		resolved := c.facts.resolve_type(arg_type, key, ptr: false, alias: true)
		base := resolved.with_refs(0)
		is_ref := resolved.is_ref() || arg_type.is_ref()
		if !is_ref && resolved.unwrap_alias() is types.String {
			return arg_id // already a string
		}
		is_char := if base is types.Primitive { base.type == .char } else { false }
		is_rune := if base is types.Primitive { base.type == .untyped_rune } else { false }
		is_bool := if base is types.Primitive { base.type in [.bool, .untyped_bool]! } else { false }
		if is_ref {
			// `&Struct` prints the struct contents. Other pointers print an address
			if base is types.Struct {
				return ast_fn_call(mut code_ast, '${c_ptr_str_prefix}${base.ident}', [
					arg_id,
					c.ctx_allocator_expr(mut code_ast, arg_scope, pos),
				], arg_scope, pos)
			}
			cast := ast_cast(mut code_ast, types.c_type_void.with_refs(1), arg_id, pos)
			return ast_fn_call(mut code_ast, c_ptr_str_fn, [cast,
				c.ctx_allocator_expr(mut code_ast, arg_scope, pos)], arg_scope, pos)
		}
		if base is types.FnType {
			return ast_literal(mut code_ast, .string, w_fn_signature(base), pos)
		}
		if base is types.Rune || is_char || is_rune {
			// `__utf8_encode_rune` (alias to `u32`)
			u32_arg := ast_cast(mut code_ast, types.Type(types.primitive(.u32)), arg_id,
				pos)
			return ast_fn_call(mut code_ast, w.c_rune_str_fn, [u32_arg,
				c.ctx_allocator_expr(mut code_ast, arg_scope, pos)], arg_scope, pos)
		} else if base is types.Primitive && !is_bool {
			concrete := match base.type {
				.untyped_int { w.Type.int }
				.untyped_float { w.Type.f64 }
				else { base.type }
			}
			cast := ast_cast(mut code_ast, types.Type(types.primitive(concrete)), arg_id,
				pos)
			member := ast_member(mut code_ast, cast, w.c_str_method, arg_scope, pos)
			return ast_call(mut code_ast, member, [cast,
				c.ctx_allocator_expr(mut code_ast, arg_scope, pos)], arg_scope, pos)
		}
	}
	// `arg.str(context.@allocator)` structs/enums/unions/arrays/maps
	member := ast_member(mut code_ast, arg_id, w.c_str_method, arg_scope, pos)
	return ast_call(mut code_ast, member, [arg_id, c.ctx_allocator_expr(mut code_ast, arg_scope,
		pos)],
		arg_scope, pos)
}

fn (mut c Cat) rewrite_string_inter(mut code_ast ast.AST) {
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
	const_strs := c.collect_const_strings(code_ast)
	mut did_rewrite := false
	for i in 0 .. original_len {
		id := ast.ExprId(i)
		expr := code_ast.expr(id)
		if expr !is ast.StringInterLitExpr {
			continue
		}
		sil := expr as ast.StringInterLitExpr
		if sil.is_comptime {
			if c.comptime_string_inter_to_lit(mut code_ast, id, sil) {
				continue
			}
			if c.rewrite.in_passes && !c.rewrite.is_comptime_compile {
				code_ast.error('(${@FILE_LINE}) compile time `\${...}` only supports literals and `::` constants',
					pos: sil.pos
				)
			}
			continue
		}
		did_rewrite = true
		c.facts.stats.desugar.string_inter_expr--
		scope_id := if sil.scope_id != '' { sil.scope_id } else { code_ast.scope_id }
		mut uses_context := false

		mut parts := []ast.ExprId{}
		mut to_free := []int{} // indexes to keep track of the const interpolation process (`x.str(...)`, `__fmt_*` <- allocates, `__str_join_and_free` frees)
		mut pending := sil.values[0] or { '' }
		for j, part_id in sil.expr_ids {
			// Inject receivers for e.g. `err` in `${err.msg()}`
			c.inject_method_receivers_in_expr(mut code_ast, part_id)
			spec := sil.fmts[j] or { '' }
			if spec != '' {
				if pending != '' {
					parts << ast_literal(mut code_ast, .string, pending, sil.pos)
					pending = ''
				}
				fmt_part, fmt_needs_free := c.make_format_call(mut code_ast, part_id,
					spec, scope_id, sil.pos)
				if fmt_needs_free {
					to_free << parts.len
				}
				parts << fmt_part
				uses_context = true
			} else if text := c.const_string_of(code_ast, part_id, const_strs) {
				pending += text
				code_ast.delete_expr(part_id)
			} else {
				if pending != '' {
					parts << ast_literal(mut code_ast, .string, pending, sil.pos)
					pending = ''
				}
				sp, uc := c.to_string_expr(mut code_ast, part_id, scope_id, sil.pos)
				// const interpolation uses intermediate heap (except literals) that must be freed
				if uc && code_ast.expr(sp) !is ast.BasicLitExpr {
					to_free << parts.len
				}
				parts << sp
				if uc {
					uses_context = true
				}
			}
			pending += sil.values[j + 1] or { '' }
		}
		if pending != '' || parts.len == 0 {
			parts << ast_literal(mut code_ast, .string, pending, sil.pos)
		}
		// `@(<allocator>)` use joins to ensure the allocations is via `<allocator>`
		acc := if parts.len == 1 && sil.at_expr == ast.c_nothing {
			parts[0]
		} else {
			c.make_str_join(mut code_ast, parts, to_free, sil.at_expr, scope_id, sil.pos)
		}
		if acc != id {
			code_ast.set_expr(id, code_ast.expr(acc))
			code_ast.set_expr(acc, ast.MarkExpr{})
		}
		if uses_context {
			c.facts.code.has_context = true
		}
	}
	if did_rewrite {
		// For resolving userland `${x.str()}` or any allocator method desugared
		c.fill_union_or_struct_init_defaults(mut code_ast)
	}
}

// is_canonical_decimal returns `true` if `s` is exactly how an integer would print as if `X.str()` is called on it.
fn is_canonical_decimal(s string) bool {
	if s.len == 0 {
		return false
	}
	if s == '0' {
		return true
	}
	if s[0] == `0` {
		return false
	}
	for ch in s {
		if ch < `0` || ch > `9` {
			return false
		}
	}
	return true
}

fn literal_to_str(e ast.BasicLitExpr) ?string {
	return match e.kind {
		.string {
			e.value
		}
		.bool {
			e.value
		}
		.integer {
			if is_canonical_decimal(e.value) {
				e.value
			} else {
				none
			}
		}
		else {
			none
		}
	}
}

// TODO: this should be done on a higher level together with some other loop already iterating...
fn (c &Cat) collect_const_strings(code_ast &ast.AST) map[string]string {
	mut m := map[string]string{}
	collect_const_strings_in(code_ast, mut m)
	for _, module_ast in c.facts.modules {
		collect_const_strings_in(&module_ast, mut m)
	}
	return m
}

// collect_const_strings_in collects string `::` constants in `decl_ast` to `m`.
fn collect_const_strings_in(decl_ast &ast.AST, mut m map[string]string) {
	for sid in decl_ast.body {
		s := decl_ast.stmt(sid)
		if s is ast.DeclStmt {
			if s.hints.has(.const) && s.value != ast.c_nothing {
				v := decl_ast.expr(s.value)
				if v is ast.BasicLitExpr {
					if val := literal_to_str(v) {
						m['${s.scope_id}.${s.ident}'] = val
					}
				}
			}
		}
	}
}

fn (c &Cat) const_string_of(code_ast &ast.AST, part_id ast.ExprId, const_strs map[string]string) ?string {
	pe := code_ast.expr(part_id)
	if pe is ast.BasicLitExpr {
		return literal_to_str(pe)
	} else if pe is ast.IdentExpr {
		// Walk parent scopes so idents in nested scopes (e.g. `$if` bodies) resolve
		mut sid := pe.scope_id
		for {
			if val := const_strs['${sid}.${pe.value}'] {
				return val
			}
			if !sid.contains('.') {
				break
			}
			sid = sid.all_before_last('.')
		}
	} else if pe is ast.MemberExpr {
		// `<module>.<const>` (also nested `<a>.<b>.<const>`)
		path := code_ast.member_ident_path(part_id)?
		if val := const_strs['${w.c_global_ident}.${path}'] {
			return val
		}
	}
	return none
}

// make_str_join builds `__str_join([<parts>], <allocator>)`, or `__str_join_and_free([<parts>], [<to_free>], <allocator>)`
// `alloc_id` is the `@(...)` or `context.@allocator` when unset
fn (mut c Cat) make_str_join(mut code_ast ast.AST, parts []ast.ExprId, to_free []int, alloc_id ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	c.facts.code.has_context = true
	alloc := if alloc_id != ast.c_nothing {
		alloc_id
	} else {
		c.ctx_allocator_expr(mut code_ast, scope_id, pos)
	}
	arr := code_ast.make_expr(ast.ArrayInitExpr{
		pos:      pos
		is_fixed: true
		exprs:    parts.clone()
		type:     types.FixedArray{
			value_type: types.c_type_string
			len:        parts.len
		}
	})
	if to_free.len == 0 {
		return ast_fn_call(mut code_ast, w.c_str_join_fn, [arr, alloc], scope_id, pos)
	}
	mut to_free_ids := []ast.ExprId{cap: to_free.len}
	for idx in to_free {
		to_free_ids << ast_literal(mut code_ast, .integer, '${idx}', pos)
	}
	to_free_arr := code_ast.make_expr(ast.ArrayInitExpr{
		pos:      pos
		is_fixed: true
		exprs:    to_free_ids
		type:     types.FixedArray{
			value_type: types.Type(types.primitive(.int))
			len:        to_free.len
		}
	})
	return ast_fn_call(mut code_ast, w.c_str_join_and_free_fn, [arr, to_free_arr, alloc],
		scope_id, pos)
}

// to_string_expr converts `part_id` to a `string`. The returned `bool` is `true` when a auto conversion was generated in `code_ast`.
fn (mut c Cat) to_string_expr(mut code_ast ast.AST, part_id ast.ExprId, scope_id string, pos w.Pos) (ast.ExprId, bool) {
	conv := c.stringify_expr(mut code_ast, part_id, scope_id, pos)
	return conv, conv != part_id
}

struct FmtSpec {
mut:
	left  bool
	zero  bool
	width int
	prec  int = -1 // -1 = unset
	kind  u8 // type letter (`d`, `x`, `f`, ...), 0 == absent
}

// parse_fmt_spec parses `[-][0][width][.prec][kind]` into a `FmtSpec`.
fn parse_fmt_spec(spec string) FmtSpec {
	mut fs := FmtSpec{}
	mut i := 0
	n := spec.len
	if i < n && spec[i] == `-` {
		fs.left = true
		i++
	}
	if i < n && spec[i] == `0` {
		fs.zero = true
		i++
	}
	for i < n && spec[i] >= `0` && spec[i] <= `9` {
		fs.width = fs.width * 10 + int(spec[i] - `0`)
		i++
	}
	if i < n && spec[i] == `.` {
		i++
		mut p := 0
		for i < n && spec[i] >= `0` && spec[i] <= `9` {
			p = p * 10 + int(spec[i] - `0`)
			i++
		}
		fs.prec = p
	}
	if i < n {
		fs.kind = spec[i]
	}
	return fs
}

// make_format_call desugars `${expr:spec}` into a `__fmt_*` (builtin) call.
// make_format_call returns `true` if the call result is an temp W allocation that must be freed.
fn (mut c Cat) make_format_call(mut code_ast ast.AST, part_id ast.ExprId, spec string, scope_id string, pos w.Pos) (ast.ExprId, bool) {
	fs := parse_fmt_spec(spec)
	alloc := c.ctx_allocator_expr(mut code_ast, scope_id, pos)
	if fs.kind == `c` {
		arg := ast_cast(mut code_ast, types.Type(types.primitive(.u32)), part_id, pos)
		return ast_fn_call(mut code_ast, w.c_fmt_char_fn, [arg, alloc], scope_id, pos), true
	}
	width := ast_literal(mut code_ast, .integer, '${fs.width}', pos)
	left := ast_literal(mut code_ast, .bool, fs.left.str(), pos)
	zero := ast_literal(mut code_ast, .bool, fs.zero.str(), pos)
	match fs.kind {
		`d` {
			arg := ast_cast(mut code_ast, types.Type(types.primitive(.i64)), part_id,
				pos)
			return ast_fn_call(mut code_ast, w.c_fmt_int_fn, [arg, width, left, zero, alloc],
				scope_id, pos), true
		}
		`x`, `X`, `o`, `b` {
			base := match fs.kind {
				`x`, `X` { 16 }
				`o` { 8 }
				else { 2 }
			}
			arg := ast_cast(mut code_ast, types.Type(types.primitive(.u64)), part_id,
				pos)
			base_lit := ast_literal(mut code_ast, .integer, '${base}', pos)
			upper := ast_literal(mut code_ast, .bool, (fs.kind == `X`).str(), pos)
			return ast_fn_call(mut code_ast, w.c_fmt_uint_fn, [arg, base_lit, upper, width, left,
				zero, alloc], scope_id, pos), true
		}
		`f`, `e` {
			prec := if fs.prec < 0 { 6 } else { fs.prec }
			arg := ast_cast(mut code_ast, types.Type(types.primitive(.f64)), part_id,
				pos)
			prec_lit := ast_literal(mut code_ast, .integer, '${prec}', pos)
			fn_name := if fs.kind == `e` { w.c_fmt_f64_exp_fn } else { w.c_fmt_f64_fn }
			return ast_fn_call(mut code_ast, fn_name, [arg, prec_lit, width, left, zero, alloc],
				scope_id, pos), true
		}
		else {
			str_part, uc := c.to_string_expr(mut code_ast, part_id, scope_id, pos)
			// const interpolation uses intermediate heap (except literals) that must be freed (`__fmt_str_and_free`)
			frees_inner := uc && code_ast.expr(str_part) !is ast.BasicLitExpr
			fn_name := if frees_inner { w.c_fmt_str_and_free_fn } else { w.c_fmt_str_fn }
			num := ast_literal(mut code_ast, .bool, (fs.zero
				&& c.is_number_expr(code_ast, part_id, scope_id)).str(), pos)
			return ast_fn_call(mut code_ast, fn_name, [str_part, width, left, zero, num, alloc],
				scope_id, pos), true
		}
	}
}

// is_number_expr returns `true` if `id` is a (non reference) integer or float value.
fn (mut c Cat) is_number_expr(code_ast &ast.AST, id ast.ExprId, scope_id string) bool {
	key := ScopeKey.from_id(scope_id)
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(id)) or { return false }
	resolved := c.facts.resolve_type(t, key, ptr: false, alias: true)
	prim := resolved.primitive() or { return false }
	return !resolved.is_ref() && w.is_number_kind(prim)
}

fn is_runtime_only_stmt(code_ast &ast.AST, sid ast.StmtId) bool {
	s := code_ast.stmt(sid)
	if s is ast.AssertStmt {
		return true
	}
	if s is ast.ExprStmt {
		e := code_ast.expr(s.expr)
		if e is ast.CallExpr {
			callee := code_ast.expr(e.callee)
			if callee is ast.IdentExpr {
				return callee.value in w.print_identifiers
			}
		}
	}
	return false
}

fn (mut c Cat) check_custom_str_methods(mut code_ast ast.AST) {
	c.check_custom_str_methods_in(mut code_ast, code_ast.body, code_ast)

	// OPTIMIZE: do not run if already checked...
	for mod_alias in c.facts.modules.keys() {
		if mod_alias == w.c_builtin_ident {
			continue
		}
		module_ast := c.facts.modules[mod_alias] or { continue }
		c.check_custom_str_methods_in(mut code_ast, module_ast.body, &module_ast)
	}
}

fn (mut c Cat) check_custom_str_methods_in(mut code_ast ast.AST, body []ast.StmtId, decl_ast &ast.AST) {
	for sid in body {
		stmt := decl_ast.stmt(sid)
		if stmt !is ast.DeclStmt {
			continue
		}
		decl := stmt as ast.DeclStmt
		value := decl_ast.expr(decl.value)
		if value !is ast.FnExpr {
			continue
		}
		fe := value as ast.FnExpr
		if !fe.is_method || fe.ident != w.c_str_method {
			continue
		}
		// params[0] is the receiver and the last param must be a `mem.Allocator`.
		ok := fe.params.len >= 2 && fe.params[fe.params.len - 1].type.unwrap_alias().ident(
			ptr: false
		) == w.c_allocator_ident
		if !ok {
			code_ast.error('(${@FILE_LINE}) `str` method must take a `${w.c_mem_allocator}` as its last argument',
				pos: fe.pos
			)
			continue
		}

		if fe.params.len > 0 {
			c.user_str_idents[fe.params[0].type.ident(ptr: false)] = true
		}
	}
}

// TODO: this is bad performance - and should be picked up by some other "thing" that iterates all exprs *anyway*
// what about even as early as the parser??

// needs_str_methods returns `true` when the program references a `str()` method.
fn needs_str_methods(code_ast &ast.AST) bool {
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.expr(ast.ExprId(i))
		if e is ast.StringInterLitExpr {
			return true
		}
		if e is ast.CallExpr {
			callee := code_ast.expr(e.callee)
			if callee is ast.IdentExpr && callee.value in w.print_identifiers {
				return true
			}
			if callee is ast.MemberExpr && callee.ident == w.c_str_method {
				return true
			}
		}
	}
	return false
}

// modules_need_str_methods returns `true` when an imported module references an overwrite of the magic `str()` method.
fn (c &Cat) modules_need_str_methods() bool {
	// OPTIMIZE: do not run if already checked...
	for mod_alias in c.facts.modules.keys() {
		if mod_alias == w.c_builtin_ident {
			continue
		}
		module_ast := c.facts.modules[mod_alias] or { continue }
		if needs_str_methods(module_ast) {
			return true
		}
	}
	return false
}

// TODO: move to ast_build
// ctx_allocator_expr builds `context.@allocator`.
fn (mut c Cat) ctx_allocator_expr(mut code_ast ast.AST, scope_id string, pos w.Pos) ast.ExprId {
	return code_ast.make_expr(ast.MemberExpr{
		pos:      pos
		left:     code_ast.make_expr(ast.ContextExpr{})
		ident:    w.c_allocator_field
		scope_id: scope_id
	})
}

fn (mut c Cat) has_user_str(receiver_ident string, scope_key ScopeKey) bool {
	if receiver_ident in c.user_str_idents {
		return true
	}
	if c.rewrite.is_comptime_compile || receiver_ident in c.comptime_only_strs {
		// A comptime compile uses *throwaway* AST...
		return false
	}
	for sid in ['${scope_key.id()}.${receiver_ident}', '${w.c_global_ident}.${receiver_ident}']! {
		if scope := c.facts.find_scope(ScopeKey.from_id(sid)) {
			if scope.find(w.c_str_method) != none {
				return true
			}
		}
	}
	return false
}

// has_generated_fn returns `true` if `fn_ident` is (already) declared in `scope_key` or in `global`.
// See also: `has_user_str`
fn (mut c Cat) has_generated_fn(fn_ident string, scope_key ScopeKey) bool {
	if c.rewrite.is_comptime_compile || fn_ident in c.comptime_only_fns {
		// A comptime compile uses *throwaway* AST...
		return false
	}
	for sid in [scope_key.id(), w.c_global_ident]! {
		if scope := c.facts.find_scope(ScopeKey.from_id(sid)) {
			if scope.find(fn_ident) != none {
				return true
			}
		}
	}
	return false
}

fn (mut c Cat) generate_str_methods(mut code_ast ast.AST) ! {
	$if time_cat ? || time_all ? {
		mut sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat ${@FN} took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if code_ast.type == .module {
		return
	}
	c.check_custom_str_methods(mut code_ast)
	if code_ast.has_errors() {
		return
	}

	if w.c_mem_module !in c.facts.modules {
		return
	}

	if !needs_str_methods(code_ast) && !c.modules_need_str_methods() {
		return
	}
	scope_key := ScopeKey.from_id(code_ast.scope_id)
	c.str_demanded = c.collect_str_demanded(code_ast)
	c.module_fixed_strs.clear()
	mut sb := strings.new_builder(1024)

	for prim in c_str_elem_primitives {
		c.gen_value_array_str(mut sb, prim, scope_key)
	}
	// `[]string` (string elements are quoted in `gen_value_array_str`)
	c.gen_value_array_str(mut sb, w.c_builtin_string_ident, scope_key)

	map_types, array_types, fixed_types := c.collect_container_str_types(code_ast, scope_key)
	for _, mtype in map_types {
		c.gen_map_str(mut sb, mtype, scope_key)
	}
	for _, atype in array_types {
		if atype.value_type.is_ref() {
			c.gen_ref_array_str(mut sb, atype.value_type, scope_key)
			continue
		}
		c.gen_value_array_str(mut sb, atype.value_type.ident(ptr: true), scope_key)
	}
	for _, ftype in fixed_types {
		c.gen_fixed_array_str(mut sb, ftype, scope_key)
	}

	c.gen_decls_str(mut sb, code_ast.body, code_ast, scope_key)

	source := sb.str()
	if source.trim_space() != '' {
		ids := c.lex_parse_and_merge(mut code_ast, w.Input{
			source: source
			type:   .code
		},
			reset_key:  ScopeKey.from_id(code_ast.scope_id)
			label:      '<auto-generated magic str methods>'
			copy_facts: true
		)!
		c.mark_automagic_str_input(code_ast, ids)

		mut new_body := ids.clone()
		new_body << code_ast.body
		code_ast.body = new_body
	}

	// `str()` for imported/builtin types
	for mod_alias in c.module_aliases_importers_first() {
		module_ast := c.facts.modules[mod_alias] or { continue }
		_ := c.generate_module_str_methods(mut code_ast, mod_alias, module_ast)!
	}
	// Temporaries used for this comptime compile only
	c.comptime_only_strs.clear()
	c.comptime_only_fns.clear()
}

// collect_str_demanded returns idents calling `str()`.
fn (mut c Cat) collect_str_demanded(code_ast &ast.AST) map[string]bool {
	mut demanded := map[string]bool{}
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		match stmt {
			ast.UnionOrStructDeclStmt { demanded[stmt.ident] = true }
			ast.EnumDeclStmt { demanded[stmt.ident] = true }
			else {}
		}
	}
	c.collect_str_demand(code_ast, true, mut demanded)

	for _, tmpl in c.decls.poly_templates {
		if !tmpl.demands_str {
			continue
		}
		if c.rewrite.is_comptime_compile && tmpl.baked.len == 0 {
			continue
		}
		demanded[w.c_typeinfo_ident] = true
		break
	}
	mut mod_keys := map[string]ScopeKey{}
	for alias, mod_ast in c.facts.modules {
		if mod_ast.scope_id == '' {
			continue
		}
		mod_keys[alias] = ScopeKey.from_id(mod_ast.scope_id)
		c.collect_str_demand(mod_ast, false, mut demanded)
	}
	prog_key := ScopeKey.from_id(code_ast.scope_id)
	for {
		before := demanded.len
		c.expand_str_demand(code_ast, prog_key, mut demanded)
		for alias, mod_key in mod_keys {
			c.expand_str_demand(c.facts.modules[alias], mod_key, mut demanded)
		}
		if demanded.len == before {
			break
		}
	}
	return demanded
}

// template_demands_typeinfo_str returns `true` if the template "stringify" a `$typeof` value.
fn template_demands_typeinfo_str(t_ast &ast.AST) bool {
	mut typeof_idents := map[string]bool{}
	for i in 1 .. t_ast.stmts.len {
		s := t_ast.stmts[i]
		if s is ast.DeclStmt && is_typeof_value(t_ast, s.value, typeof_idents) {
			typeof_idents[s.ident] = true
		}
	}
	for i in 1 .. t_ast.exprs.len {
		e := t_ast.expr(ast.ExprId(i))
		match e {
			ast.MemberExpr {
				if e.ident == w.c_str_method && is_typeof_value(t_ast, e.left, typeof_idents) {
					return true
				}
			}
			ast.CallExpr {
				callee := t_ast.expr(e.callee)
				if callee is ast.IdentExpr && callee.value in w.print_identifiers && e.args.len == 1
					&& is_typeof_value(t_ast, e.args[0], typeof_idents) {
					return true
				}
			}
			ast.StringInterLitExpr {
				for part in e.expr_ids {
					if is_typeof_value(t_ast, part, typeof_idents) {
						return true
					}
				}
			}
			else {}
		}
	}
	return false
}

// is_typeof_value returns `true` if `expr_id` is a `$typeof(...)`
fn is_typeof_value(t_ast &ast.AST, expr_id ast.ExprId, typeof_idents map[string]bool) bool {
	if expr_id == ast.c_nothing {
		return false
	}
	e := t_ast.expr(expr_id)
	return match e {
		ast.CompTimeExpr { e.ident == .typeof }
		ast.IdentExpr { e.value in typeof_idents }
		ast.MemberExpr { is_typeof_value(t_ast, e.left, typeof_idents) }
		ast.GroupExpr { is_typeof_value(t_ast, e.expr, typeof_idents) }
		else { false }
	}
}

fn (mut c Cat) collect_str_demand(code_ast &ast.AST, with_inits bool, mut demanded map[string]bool) {
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.expr(ast.ExprId(i))
		match e {
			ast.UnionOrStructInitExpr {
				if with_inits {
					demanded[e.type_ident] = true
				}
			}
			ast.MemberExpr {
				if e.ident == w.c_str_method {
					c.add_str_demand(code_ast, e.left, e.scope_id, mut demanded)
				}
			}
			ast.CallExpr {
				callee := code_ast.expr(e.callee)
				if callee is ast.IdentExpr && callee.value in w.print_identifiers && e.args.len == 1 {
					c.add_str_demand(code_ast, e.args[0], e.scope_id, mut demanded)
				}
			}
			ast.StringInterLitExpr {
				for part in e.expr_ids {
					c.add_str_demand(code_ast, part, e.scope_id, mut demanded)
				}
			}
			else {}
		}
	}
}

fn (mut c Cat) add_str_demand(code_ast &ast.AST, expr_id ast.ExprId, scope_id string, mut demanded map[string]bool) {
	if expr_id == ast.c_nothing {
		return
	}
	key := ScopeKey.from_id(if scope_id != '' { scope_id } else { code_ast.scope_id })
	t := c.infer_type_from_expr(code_ast, key, code_ast.expr(expr_id)) or { return }
	c.add_type_str_demand(c.facts.resolve_type(t, key), key, mut demanded)
}

fn (mut c Cat) add_type_str_demand(t types.Type, key ScopeKey, mut demanded map[string]bool) {
	base := t.with_refs(0).unwrap_alias()
	match base {
		types.Array, types.FixedArray {
			c.add_type_str_demand(base.value_type, key, mut demanded)
		}
		types.Map {
			c.add_type_str_demand(base.key_type, key, mut demanded)
			c.add_type_str_demand(base.value_type, key, mut demanded)
		}
		types.Struct, types.Union, types.Enum {
			demanded[base.ident()] = true
		}
		types.Deferred, types.TRef {
			demanded[base.ident] = true
		}
		else {}
	}
}

fn (mut c Cat) expand_str_demand(code_ast &ast.AST, key ScopeKey, mut demanded map[string]bool) {
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt is ast.UnionOrStructDeclStmt {
			if stmt.ident !in demanded {
				continue
			}
			for f in stmt.fields {
				if f.type.is_ref() {
					continue
				}
				c.add_type_str_demand(c.facts.resolve_type(f.type, key), key, mut demanded)
			}
		}
	}
}

fn (mut c Cat) module_array_str_elems(module_ast &ast.AST, scope_key ScopeKey) []string {
	mut elems := []string{}
	for sid in module_ast.body {
		stmt := module_ast.stmt(sid)
		if stmt is ast.UnionOrStructDeclStmt {
			if w.is_builtin_type_ident(stmt.ident) {
				continue
			}
			if stmt.ident !in c.str_demanded {
				continue
			}
			for f in stmt.fields {
				resolved := c.facts.resolve_type(f.type, scope_key).unwrap_alias()
				if resolved !is types.Array {
					continue
				}
				elem := (resolved as types.Array).value_type.unwrap_alias()
				if elem !is types.Primitive && elem !is types.String {
					continue
				}
				ident := elem.ident()
				if ident !in elems {
					elems << ident
				}
			}
		}
	}
	return elems
}

// module_container_str_types returns the map and fixed array types the `str()` methods of `module_ast` has.
// map key = `#[K]V` / `[N]T` receiver.
fn (mut c Cat) module_container_str_types(module_ast &ast.AST, scope_key ScopeKey) (map[string]types.Map, map[string]types.FixedArray) {
	mut maps := map[string]types.Map{}
	mut arrays := map[string]types.Array{}
	mut fixed := map[string]types.FixedArray{}
	for sid in module_ast.body {
		stmt := module_ast.stmt(sid)
		if stmt is ast.UnionOrStructDeclStmt {
			if w.is_builtin_type_ident(stmt.ident) || stmt.ident !in c.str_demanded {
				continue
			}
			for f in stmt.fields {
				resolved := c.facts.resolve_type(f.type, scope_key, alias: true, ptr: false)
				c.register_container_str(resolved, scope_key, mut maps, mut arrays, mut
					fixed)
			}
		}
	}
	return maps, fixed
}

// generate_module_str_methods generates `str()` methods for `module_ast` complex types `<module>.<Type>.str`.
// generate_module_str_methods returns the statement ids of the generated methods merged into `code_ast`.
fn (mut c Cat) generate_module_str_methods(mut code_ast ast.AST, mod_alias string, module_ast ast.AST) ![]ast.StmtId {
	if module_ast.scope_id == '' {
		return []
	}
	mod_scope_key := ScopeKey.from_id(module_ast.scope_id)
	mut sb := strings.new_builder(256)
	for elem_ident in c.module_array_str_elems(&module_ast, mod_scope_key) {
		c.gen_value_array_str(mut sb, elem_ident, mod_scope_key)
	}
	mod_maps, mut mod_fixed := c.module_container_str_types(&module_ast, mod_scope_key)
	for receiver, ftype in c.module_fixed_strs[module_ast.scope_id] {
		mod_fixed[receiver] = ftype
	}
	for _, ftype in mod_fixed {
		c.gen_fixed_array_str(mut sb, ftype, mod_scope_key)
	}
	for _, mtype in mod_maps {
		c.gen_map_str(mut sb, mtype, mod_scope_key)
	}
	c.gen_decls_str(mut sb, module_ast.body, &module_ast, mod_scope_key)

	source := sb.str()
	if source.trim_space() == '' {
		return []
	}
	ids := c.lex_parse_and_merge(mut code_ast, w.Input{
		source: source
		type:   .code
	},
		reset_key:  mod_scope_key
		label:      '<auto-generated magic str methods for module ${mod_alias}>'
		copy_facts: true
	)!
	c.mark_automagic_str_input(code_ast, ids)

	mut new_body := ids.clone()
	new_body << code_ast.body
	code_ast.body = new_body
	return ids
}

// generate_str_methods_for_comptime generates implicit `str()` methods for string interpolation in *throwaway* comptime AST.
// generate_str_methods_for_comptime returns the merged statement ids.
fn (mut c Cat) generate_str_methods_for_comptime(mut code_ast ast.AST) ![]ast.StmtId {
	if w.c_mem_module !in c.facts.modules {
		return []
	}
	scope_key := ScopeKey.from_id(code_ast.scope_id)
	saved_demanded := c.str_demanded.clone()
	saved_module_fixed := c.module_fixed_strs.clone()
	defer {
		c.str_demanded = saved_demanded.clone()
		c.module_fixed_strs = saved_module_fixed.clone()
	}

	saved_automagic := c.automagic_str_input_ids.clone()
	defer {
		c.automagic_str_input_ids = saved_automagic.clone()
	}
	saved_rewrite := c.rewrite.is_comptime_compile
	defer {
		c.rewrite.is_comptime_compile = saved_rewrite
	}
	c.rewrite.is_comptime_compile = true

	c.check_custom_str_methods(mut code_ast)
	if code_ast.has_errors() {
		return []
	}
	c.str_demanded = c.collect_str_demanded(code_ast)
	c.module_fixed_strs.clear()
	mut sb := strings.new_builder(512)

	for prim in c_str_elem_primitives {
		c.gen_value_array_str(mut sb, prim, scope_key)
	}
	// `[]string`
	c.gen_value_array_str(mut sb, w.c_builtin_string_ident, scope_key)

	map_types, array_types, fixed_types := c.collect_container_str_types(code_ast, scope_key)
	for _, mtype in map_types {
		c.gen_map_str(mut sb, mtype, scope_key)
	}
	for _, atype in array_types {
		if atype.value_type.is_ref() {
			c.gen_ref_array_str(mut sb, atype.value_type, scope_key)
			continue
		}
		c.gen_value_array_str(mut sb, atype.value_type.ident(ptr: true), scope_key)
	}
	for _, ftype in fixed_types {
		c.gen_fixed_array_str(mut sb, ftype, scope_key)
	}

	c.gen_decls_str(mut sb, code_ast.body, code_ast, scope_key)
	source := sb.str()
	mut ids := []ast.StmtId{}
	if source.trim_space() != '' {
		ids = c.lex_parse_and_merge(mut code_ast, w.Input{
			source: source
			type:   .code
		},
			reset_key:  scope_key
			label:      '<comptime auto-generated magic str methods>'
			copy_facts: true
		)!
		c.mark_comptime_only(code_ast, ids)
		c.mark_automagic_str_input(code_ast, ids)
		mut new_body := ids.clone()
		new_body << code_ast.body
		code_ast.body = new_body
	}
	// `str()` for demanded imported module types (e.g. inside poly instances baked into a module)
	for mod_alias in c.module_aliases_importers_first() {
		module_ast := c.facts.modules[mod_alias] or { continue }
		mod_ids := c.generate_module_str_methods(mut code_ast, mod_alias, module_ast)!

		c.mark_comptime_only(code_ast, mod_ids)
		ids << mod_ids
	}
	return ids
}

// mark_comptime_only marks the generated fns and `str()` methods `ids` as part of a *throwaway* comptime AST.
fn (mut c Cat) mark_comptime_only(code_ast &ast.AST, ids []ast.StmtId) {
	for id in ids {
		stmt := code_ast.stmt(id)
		if stmt !is ast.DeclStmt {
			continue
		}
		value := code_ast.expr((stmt as ast.DeclStmt).value)
		if value !is ast.FnExpr {
			continue
		}
		fe := value as ast.FnExpr
		if fe.is_method && fe.params.len > 0 {
			c.comptime_only_strs[fe.params[0].type.ident(ptr: false)] = true
		} else {
			c.comptime_only_fns[(stmt as ast.DeclStmt).ident] = true
		}
	}
}

// gen_decls_str writes `str()` methods for demanded types in `body`.
fn (mut c Cat) gen_decls_str(mut sb strings.Builder, body []ast.StmtId, decl_ast &ast.AST, scope_key ScopeKey) {
	for sid in body {
		stmt := decl_ast.stmt(sid)
		if stmt is ast.UnionOrStructDeclStmt && stmt.ident !in c.str_demanded {
			continue
		}
		if stmt is ast.EnumDeclStmt && stmt.ident !in c.str_demanded {
			continue
		}
		match stmt {
			ast.UnionOrStructDeclStmt {
				// `@[foreign]` / `@[typedef]` = external C types
				// TODO: generate W `str()` for them also from what we see in W...
				is_c_type := stmt.attributes.has(w.c_attr_foreign)
					|| stmt.attributes.has(w.c_attr_typedef)
				// `any` is a builtin type ident, but just a struct...
				is_plain := !w.is_builtin_type_ident(stmt.ident)
					|| stmt.ident == w.c_builtin_any_ident
				if is_plain && !is_c_type {
					c.gen_struct_str(mut sb, stmt.ident, stmt.fields, scope_key, stmt.is_union)
					c.gen_value_array_str(mut sb, stmt.ident, scope_key)

					if !stmt.attributes.has(w.c_attr_params) {
						c.gen_ptr_struct_str(mut sb, stmt.ident, stmt.fields, scope_key,
							stmt.is_union)
						c.gen_ptr_array_str(mut sb, stmt.ident, scope_key)
					}
				}
			}
			ast.EnumDeclStmt {
				c.gen_enum_str(mut sb, stmt, scope_key)
				c.gen_value_array_str(mut sb, stmt.ident, scope_key)
			}
			else {}
		}
	}
}

// struct_str_body generates the body of a struct/union `str()` method.
fn (mut c Cat) struct_str_body(recv string, ident string, fields []ast.StructField, amp string, scope_key ScopeKey, is_union bool) string {
	if is_union {
		// A union's "active" field is not known at compile time...
		// NOTE: heap copy so the caller can free the result like every other `str()` return in W
		return "  return '${amp}${ident}{...}'.clone(a)\n"
	}
	mut sb := strings.new_builder(256)
	defer { unsafe { sb.free() } }
	sb.write_string('  __b := __sb_new(${w.c_builtin_context_ident}.${w.c_at_allocator_key})\n')
	sb.write_string("  __sb_write(&__b, '${amp}${ident} {')\n")
	for f in fields {
		resolved0 := c.facts.resolve_type(f.type, scope_key).unwrap_alias()

		resolved := if resolved0 is types.Deferred {
			type_opt, _ := c.facts.find_type(resolved0.ident, ScopeKey.from_id(resolved0.scope_id))
			if rt := type_opt {
				c.facts.resolve_type(rt, scope_key).unwrap_alias()
			} else {
				types.Type(resolved0)
			}
		} else {
			resolved0
		}
		sb.write_string("  __sb_write(&__b, '\\n  ${f.ident}: ')\n")
		if resolved is types.String {
			sb.write_string("  __sb_write(&__b, '\\'')\n") // opening quote
			sb.write_string('  __sb_write(&__b, ${recv}.${f.ident})\n')
			sb.write_string("  __sb_write(&__b, '\\'')\n") // closing quote
		} else if resolved is types.FnType {
			sb.write_string("  __sb_write(&__b, '<fn>')\n") // TODO: should print... what exactly?
		} else if f.type.is_ref() || resolved.is_ref() || resolved.is_void() {
			sb.write_string("  __sb_write(&__b, '<ptr>')\n") // TODO: nested pointer printing?
		} else {
			sb.write_string('  __sb_write_indented_and_free(&__b, ${recv}.${f.ident}.${w.c_str_method}(${w.c_builtin_context_ident}.${w.c_at_allocator_key}))\n')
		}
	}
	sb.write_string("  __sb_write(&__b, '\\n}')\n")
	sb.write_string('  __r := __sb_finish(&__b, a)\n')
	sb.write_string('  __sb_free(&__b)\n')
	sb.write_string('  return __r\n')
	return sb.str()
}

// mark_automagic_str_input records the input id of the automagic `str` methods `ids`.
fn (mut c Cat) mark_automagic_str_input(code_ast &ast.AST, ids []ast.StmtId) {
	if ids.len > 0 {
		c.automagic_str_input_ids[code_ast.stmt(ids[0]).pos.input_id] = true
	}
}

fn (mut c Cat) gen_struct_str(mut sb strings.Builder, ident string, fields []ast.StructField, scope_key ScopeKey, is_union bool) {
	if c.has_user_str(ident, scope_key) {
		return
	}
	sb.write_string('fn (${c_gen_recv} ${ident}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n')
	sb.write_string(c.struct_str_body(c_gen_recv, ident, fields, '', scope_key, is_union))
	sb.write_string('}\n')
}

fn (mut c Cat) gen_ptr_struct_str(mut sb strings.Builder, ident string, fields []ast.StructField, scope_key ScopeKey, is_union bool) {
	if c.has_generated_fn('${c_ptr_str_prefix}${ident}', scope_key) {
		return
	}
	sb.write_string('fn ${c_ptr_str_prefix}${ident}(${c_gen_recv} &${ident}, a ${w.c_mem_allocator}) string {\n')

	sb.write_string("  if ${c_gen_recv} == nil { return 'nil'.clone(a) }\n") // NOTE: heap copy so the caller can free the result, like every other `str()` return in W
	sb.write_string(c.struct_str_body(c_gen_recv, ident, fields, '&', scope_key, is_union))
	sb.write_string('}\n')
}

fn (mut c Cat) gen_value_array_str(mut sb strings.Builder, elem_ident string, scope_key ScopeKey) {
	if c.has_user_str('[]${elem_ident}', scope_key) {
		return
	}
	if elem_ident == w.c_builtin_string_ident {
		c.write_array_str(mut sb, '[]${elem_ident}', '${c_gen_recv}[i]', true)
	} else {
		// NOTE: `__el` is a local element because a method call *directly* on an index receiver (`it[i].str()`) is flaky / fragile in the VM...
		c.write_array_str(mut sb, '[]${elem_ident}', '__el.${w.c_str_method}(context.${w.c_at_allocator_key})',
			false)
	}
}

// module_aliases_importers_first returns modules before their imports.
fn (c &Cat) module_aliases_importers_first() []string {
	mut aliases := c.facts.modules.keys()
	aliases.reverse_in_place()
	return aliases
}

// fixed_array_str_module_scope returns the scope id of the module that declares `fa`'s element type, or `none`
fn (c &Cat) fixed_array_str_module_scope(fa types.FixedArray) ?string {
	base := fa.value_type.unwrap_alias().with_refs(0)
	decl_scope_id := match base {
		types.Struct, types.Union, types.Enum { base.scope_id }
		else { return none }
	}
	for _, module_ast in c.facts.modules {
		if module_ast.scope_id == decl_scope_id {
			return decl_scope_id
		}
	}
	return none
}

// fixed_array_str_receiver returns the `[N]T` receiver for a fixed array `str()` method.
fn fixed_array_str_receiver(fa types.FixedArray) string {
	return '[${fa.len}]${fa.value_type.ident(ptr: true)}'
}

// gen_fixed_array_str generates a `[N]T` fixed array `str()` method.
fn (mut c Cat) gen_fixed_array_str(mut sb strings.Builder, fa types.FixedArray, scope_key ScopeKey) {
	if fa.len < 0 {
		// unresolved length
		return
	}
	receiver := fixed_array_str_receiver(fa)
	if c.has_user_str(receiver, scope_key) {
		return
	}
	if fa.value_type.is_ref() {
		c.write_array_str(mut sb, receiver, ref_str_expr(fa.value_type, '__el'), false)
		return
	}
	if fa.value_type.unwrap_alias() is types.String {
		c.write_array_str(mut sb, receiver, '${c_gen_recv}[i]', true)
		return
	}
	c.write_array_str(mut sb, receiver, '__el.${w.c_str_method}(context.${w.c_at_allocator_key})',
		false)
}

// ref_str_expr returns the expression that converts `ident`, a `&T` array element or map value, to a string.
fn ref_str_expr(elem types.Type, ident string) string {
	base := elem.unwrap_alias().with_refs(0)
	return match base {
		types.Struct, types.Union {
			'${c_ptr_str_prefix}${base.ident}(${ident}, context.${w.c_at_allocator_key})'
		}
		else {
			'${c_ptr_str_fn}(&void(${ident}), context.${w.c_at_allocator_key})'
		}
	}
}

// gen_ref_array_str generates `[]&T` array `str()` method.
fn (mut c Cat) gen_ref_array_str(mut sb strings.Builder, elem types.Type, scope_key ScopeKey) {
	receiver := '[]${elem.ident(ptr: true)}'
	if c.has_user_str(receiver, scope_key) {
		return
	}
	c.write_array_str(mut sb, receiver, ref_str_expr(elem, '__el'), false)
}

fn (mut c Cat) gen_ptr_array_str(mut sb strings.Builder, ident string, scope_key ScopeKey) {
	if c.has_user_str('[]&${ident}', scope_key) {
		return
	}
	c.write_array_str(mut sb, '[]&${ident}', '${c_ptr_str_prefix}${ident}(__el, context.${w.c_at_allocator_key})',
		false)
}

// write_array_str emits an array `str()` method.
fn (mut c Cat) write_array_str(mut sb strings.Builder, receiver string, elem string, borrowed_string bool) {
	sb.write_string('fn (${c_gen_recv} ${receiver}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n')
	sb.write_string('  __b := __sb_new(${w.c_builtin_context_ident}.${w.c_at_allocator_key})\n')
	sb.write_string("  __sb_write(&__b, '[')\n")
	sb.write_string('  i := 0\n')
	sb.write_string('  for i < ${c_gen_recv}.len {\n')
	sb.write_string("    if i > 0 { __sb_write(&__b, ', ') }\n")
	if borrowed_string {
		sb.write_string("    __sb_write(&__b, '\\'')\n")
		sb.write_string('    __sb_write(&__b, ${elem})\n')
		sb.write_string("    __sb_write(&__b, '\\'')\n")
	} else {
		// NOTE: `__el` is a local element because a method call *directly* on an index receiver (`it[i].str()`) is flaky / fragile in the VM...
		sb.write_string('    __el := ${c_gen_recv}[i]\n')
		sb.write_string('    __sb_write_and_free(&__b, ${elem})\n')
	}
	sb.write_string('    i = i + 1\n')
	sb.write_string('  }\n')
	sb.write_string("  __sb_write(&__b, ']')\n")
	sb.write_string('  __r := __sb_finish(&__b, a)\n')
	sb.write_string('  __sb_free(&__b)\n')
	sb.write_string('  return __r\n}\n')
}

// write_map_str emits a `#[K]V` map `str()` method (format `#{k: v, ...}`).
fn (mut c Cat) write_map_str(mut sb strings.Builder, key_ident string, value_ident string, key_is_str bool, val_type types.Type, scope_key ScopeKey) {
	sb.write_string('fn (${c_gen_recv} #[${key_ident}]${value_ident}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n')
	sb.write_string('  __b := __sb_new(${w.c_builtin_context_ident}.${w.c_at_allocator_key})\n')
	sb.write_string("  __sb_write(&__b, '#{')\n")
	sb.write_string('  __first := true\n')
	sb.write_string('  for __k, __v in ${c_gen_recv} {\n')
	sb.write_string("    if !__first { __sb_write(&__b, ', ') }\n")
	sb.write_string('    __first = false\n')
	c.write_map_str_key(mut sb, '__k', key_is_str)
	sb.write_string("    __sb_write(&__b, ': ')\n")
	c.write_map_str_value(mut sb, '__v', val_type, scope_key)
	sb.write_string('  }\n')
	sb.write_string("  __sb_write(&__b, '}')\n")
	sb.write_string('  __r := __sb_finish(&__b, a)\n')
	sb.write_string('  __sb_free(&__b)\n')
	sb.write_string('  return __r\n}\n')
}

// write_map_str_key writes a map key (primitive or string) into the builder.
fn (mut c Cat) write_map_str_key(mut sb strings.Builder, ident string, is_str bool) {
	if is_str {
		sb.write_string("    __sb_write(&__b, '\\'')\n")
		sb.write_string('    __sb_write(&__b, ${ident})\n')
		sb.write_string("    __sb_write(&__b, '\\'')\n")
	} else {
		sb.write_string('    __sb_write_and_free(&__b, ${ident}.${w.c_str_method}(${w.c_builtin_context_ident}.${w.c_at_allocator_key}))\n')
	}
}

// write_map_str_value writes a map value into the builder.
fn (mut c Cat) write_map_str_value(mut sb strings.Builder, ident string, val_type types.Type, scope_key ScopeKey) {
	resolved := c.facts.resolve_type(val_type, scope_key, ptr: false, alias: true).unwrap_alias()
	base := resolved.with_refs(0)
	if !resolved.is_ref() && base is types.String {
		sb.write_string("    __sb_write(&__b, '\\'')\n")
		sb.write_string('    __sb_write(&__b, ${ident})\n')
		sb.write_string("    __sb_write(&__b, '\\'')\n")
	} else if resolved.is_ref() {
		sb.write_string('    __sb_write_and_free(&__b, ${ref_str_expr(resolved, ident)})\n')
	} else {
		sb.write_string('    __sb_write_and_free(&__b, ${ident}.${w.c_str_method}(${w.c_builtin_context_ident}.${w.c_at_allocator_key}))\n')
	}
}

// gen_map_str emits the `str()` method for a concrete `#[K]V` map type.
fn (mut c Cat) gen_map_str(mut sb strings.Builder, mtype types.Map, scope_key ScopeKey) {
	if c.has_user_str(mtype.ident(), scope_key) {
		return
	}
	key_ident := mtype.key_type.ident(ptr: false)
	value_ident := mtype.value_type.ident(ptr: true)
	key_is_str := c.facts.resolve_type(mtype.key_type, scope_key, alias: true).unwrap_alias() is types.String
	c.write_map_str(mut sb, key_ident, value_ident, key_is_str, mtype.value_type, scope_key)
}

// is_map_str_key_type returns `true` for a map *key* that has a generated `str()`.
fn is_map_str_key_type(t types.Type) bool {
	if t.is_ref() {
		return false
	}
	base := t.unwrap_alias().with_refs(0)
	return base is types.Primitive || base is types.String || base is types.Enum
}

// is_map_str_value_type returns `true` for a map *value* that has a generated `str()`.
fn is_map_str_value_type(t types.Type) bool {
	if t.is_ref() {
		return true
	}
	base := t.unwrap_alias().with_refs(0)
	return base is types.Primitive || base is types.String || base is types.Struct
		|| base is types.Enum || base is types.Array || base is types.Map
		|| base is types.FixedArray
}

// collect_str_convert_exprs returns exprs converted to strings.
fn (c &Cat) collect_str_convert_exprs(code_ast &ast.AST) []ast.ExprId {
	mut out := []ast.ExprId{}
	for i in 1 .. code_ast.exprs.len {
		e := code_ast.expr(ast.ExprId(i))
		match e {
			ast.StringInterLitExpr {
				out << e.expr_ids
			}
			ast.CallExpr {
				callee := code_ast.expr(e.callee)
				if callee is ast.IdentExpr {
					if callee.value in w.print_identifiers {
						out << e.args
					}
				} else if callee is ast.MemberExpr {
					if callee.ident == w.c_str_method {
						out << callee.left
					}
				}
			}
			else {}
		}
	}
	return out
}

// collect_container_str_types returns the map, nested-array and fixed array types converted to strings.
fn (mut c Cat) collect_container_str_types(code_ast &ast.AST, scope_key ScopeKey) (map[string]types.Map, map[string]types.Array, map[string]types.FixedArray) {
	mut maps := map[string]types.Map{}
	mut arrays := map[string]types.Array{}
	mut fixed := map[string]types.FixedArray{}
	for id in c.collect_str_convert_exprs(code_ast) {
		e := code_ast.expr(id)
		key := if s := c.expr_scope_id(code_ast, id) { ScopeKey.from_id(s) } else { scope_key }
		t := c.infer_type_from_expr(code_ast, key, e) or { continue }
		resolved := c.facts.resolve_type(t, key, alias: true, ptr: false)
		c.register_container_str(resolved, key, mut maps, mut arrays, mut fixed)
	}
	for sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt is ast.UnionOrStructDeclStmt && stmt.ident in c.str_demanded {
			for f in stmt.fields {
				resolved := c.facts.resolve_type(f.type, scope_key, alias: true, ptr: false)
				c.register_container_str(resolved, scope_key, mut maps, mut arrays, mut
					fixed)
			}
		}
	}
	return maps, arrays, fixed
}

fn (mut c Cat) register_container_str(t types.Type, key ScopeKey, mut maps map[string]types.Map, mut arrays map[string]types.Array, mut fixed map[string]types.FixedArray) {
	if t.is_ref() {
		return
	}
	base := t.unwrap_alias().with_refs(0)
	if base is types.Array {
		elem := c.map_concrete(base.value_type, key)
		eb := elem.unwrap_alias().with_refs(0)
		if elem.is_ref() {
			if eb !is types.Struct && eb !is types.Union {
				arrays['[]${elem.ident(ptr: true)}'] = types.Array{
					value_type: elem
				}
			}
		} else if eb is types.Array || eb is types.Map || eb is types.FixedArray {
			atype := types.Array{
				value_type: elem
			}
			arrays[atype.ident()] = atype
			c.register_container_str(elem, key, mut maps, mut arrays, mut fixed)
		}
	} else if base is types.FixedArray {
		ev := base.value_type.with_refs(0)
		if ev is types.Deferred && ev.poly_args.len > 0 {
			return
		}
		elem := c.map_concrete(base.value_type, key)
		ftype := types.FixedArray{
			value_type: elem
			len:        base.len
		}

		if mod_scope_id := c.fixed_array_str_module_scope(ftype) {
			c.module_fixed_strs[mod_scope_id][fixed_array_str_receiver(ftype)] = ftype
		} else {
			fixed[fixed_array_str_receiver(ftype)] = ftype
		}
		c.register_container_str(elem, key, mut maps, mut arrays, mut fixed)
	} else if base is types.Map {
		kc := c.map_concrete(base.key_type, key)
		vc := c.map_concrete(base.value_type, key)
		if is_map_str_key_type(kc) && is_map_str_value_type(vc) {
			mtype := types.Map{
				key_type:   kc
				value_type: vc
			}
			maps[mtype.ident()] = mtype
		}
		c.register_container_str(kc, key, mut maps, mut arrays, mut fixed)
		c.register_container_str(vc, key, mut maps, mut arrays, mut fixed)
	}
}

fn (mut c Cat) gen_enum_str(mut sb strings.Builder, decl ast.EnumDeclStmt, scope_key ScopeKey) {
	if c.has_user_str(decl.ident, scope_key) {
		return
	}
	sb.write_string('fn (${c_gen_recv} ${decl.ident}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n')
	for f in decl.fields {
		// NOTE: heap copy so the caller can free the result like every other `str()` return in W
		sb.write_string('  if ${c_gen_recv} == ${decl.ident}.${f.ident} { return \'.${f.ident}\'.clone(a) }\n')
	}
	sb.write_string("  panic('unknown enum branch auto `.str()`, this should never happen')\n}\n")
}
