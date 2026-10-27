// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Generation of magic `str()` methods

$import mem
$import strings
$import w
$import w.ast
$import w.facts
$import w.types

$if @d.time_cat || @d.time_all {
	$import time
}

c_str_join_fn :: '__str_join'

c_str_join_and_free_fn :: '__str_join_and_free'

c_fmt_char_fn :: '__fmt_char'

c_fmt_int_fn :: '__fmt_int'

c_fmt_uint_fn :: '__fmt_uint'

c_fmt_f64_fn :: '__fmt_f64'

c_fmt_f64_exp_fn :: '__fmt_f64_exp'

c_fmt_str_fn :: '__fmt_str'

c_fmt_str_and_free_fn :: '__fmt_str_and_free'

c_rune_str_fn :: '__utf8_encode_rune'

c_ptr_str_fn :: 'ptr_str'

c_gen_recv :: 'it'

c_gen_str_preamble_len :: 12

// TODO: really? Another separate list... *sigh*
c_str_elem_primitives :[16]string: [
	'int',
	'i8',
	'i16',
	'i32',
	'i64',
	'isize',
	'u8',
	'u16',
	'u32',
	'u64',
	'usize',
	'char',
	'bool',
	'f32',
	'f64',
	'string',
]

fn (c &Cat) rewrite_print_calls(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_print_calls took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	original_len := code_ast.exprs.len
	for i := ast.ExprId(0); i < original_len; i++ {
		expr := code_ast.expr(i)
		if expr.kind != .call {
			continue
		}
		if expr.data.call.exprs.len != 1 {
			continue
		}
		callee := code_ast.expr(expr.data.call.left)
		if callee.kind != .ident {
			continue
		}
		if !w.is_print_ident(callee.data.ident.value) {
			continue
		}
		arg_id := expr.data.call.exprs[0]

		arg_scope := c.expr_scope_id(code_ast, arg_id) or { expr.data.call.scope_id }
		new_arg := c.stringify_expr(code_ast, arg_id, arg_scope, expr.pos)
		if new_arg == arg_id {
			continue // already a string
		}
		call := expr
		args := []ast.ExprId{cap: 1, @allocator: code_ast.allocator}
		args << new_arg
		call.data.call.exprs = args
		code_ast.set_expr(i, call)
		c.facts.code.has_context = true
	}
}

// w_fn_signature return the string representation of a function value, e.g. `fn (int, string) bool`.
fn w_fn_signature(ts &types.Types, tid types.TypeId, al mem.Allocator) string {
	rec := ts.get(tid)
	sb := strings.new_builder(32, al)
	defer {
		sb.free()
	}
	sb.write_string('fn (')
	for i, param in rec.data.fnt.params {
		sb.write_string(ts.ident(param.tid))
		if i < rec.data.fnt.params.len - 1 {
			sb.write_string(', ')
		}
	}
	sb.write_string(')')
	rt := rec.data.fnt.return_type
	if rt > 0 && ts.kind_of(rt) != .void_type {
		sb.write_string(' ${ts.ident(rt)}'@temp)
	}
	return sb.clone(al)
}

// stringify_expr returns an expression that converts `arg_id` to a `string`.
// TODO: these string outputs are not set in stone yet...
fn (c &Cat) stringify_expr(code_ast &ast.Ast, arg_id ast.ExprId, arg_scope string, pos w.Pos) ast.ExprId {
	arg_expr := code_ast.expr(arg_id)
	if arg_expr.kind == .error_expr {
		return arg_id // leave errors
	}
	arg_type := c.infer.infer_type_from_expr(code_ast, arg_scope, arg_id) or { 0 }
	if arg_type <= 0 {
		// `arg.str(context.@allocator)` structs/enums/unions/arrays/maps
		return c.str_method_call(code_ast, arg_id, arg_scope, pos)
	}
	kept_alias := c.facts.resolve_type(arg_type, arg_scope, ptr: false, nested: true)
	if !c.types_reg.is_ref(kept_alias) && c.types_reg.kind_of(kept_alias) == .alias_type {
		// alias methods with `@[shadow]` (e.g. `rune.str()`) take precedence over the type under the alias
		alias_scope_id := c.facts.scope_id_of(kept_alias, arg_scope)
		if alias_scope_id != '' && c.facts.find_in_scope(w.c_str_method, alias_scope_id).found() {
			return c.str_method_call(code_ast, arg_id, arg_scope, pos)
		}
	}
	resolved := c.facts.resolve_type(arg_type, arg_scope, ptr: false, alias: true, nested: true)
	base := c.types_reg.with_refs(resolved, 0)
	is_ref := c.types_reg.is_ref(resolved) || c.types_reg.is_ref(arg_type)
	base_kind := c.types_reg.kind_of(base)
	if !is_ref && c.types_reg.kind_of(c.types_reg.unwrap_alias(resolved)) == .string_type {
		return arg_id // already a string
	}
	base_rec := c.types_reg.get(base)
	base_prim := if base_rec.kind == .primitive { base_rec.data.prim.prim } else { types.Prim.unknown }
	is_prim := base_kind == .primitive
	is_char := is_prim && base_prim == .char
	is_rune := is_prim && base_prim == .untyped_rune
	is_bool := is_prim && (base_prim == .bool || base_prim == .untyped_bool)
	if is_ref {
		// `&Struct` prints the struct contents. Other pointers print an address
		if base_kind == .struct_type {
			args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
			args << arg_id
			args << c.ctx_allocator_expr(code_ast, arg_scope, pos)
			name := '${w.c_ptr_str_prefix}${c.types_reg.bare_ident(base)}'@(c.allocator)
			return ast_fn_call(code_ast, name, args, arg_scope, pos)
		}
		cast := ast_cast(code_ast, c.types_reg.with_refs(c.types_reg.tid_void(), 1), arg_id, pos)
		args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		args << cast
		args << c.ctx_allocator_expr(code_ast, arg_scope, pos)
		return ast_fn_call(code_ast, c_ptr_str_fn, args, arg_scope, pos)
	}
	if base_kind == .fn_type {
		return ast_literal(code_ast, .string, w_fn_signature(c.types_reg, base, code_ast.allocator), pos)
	}
	if base_kind == .rune_type || is_char || is_rune {
		// `__utf8_encode_rune` (alias to `u32`)
		u32_arg := ast_cast(code_ast, c.types_reg.add_primitive(.u32), arg_id, pos)
		args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		args << u32_arg
		args << c.ctx_allocator_expr(code_ast, arg_scope, pos)
		return ast_fn_call(code_ast, c_rune_str_fn, args, arg_scope, pos)
	}
	if is_prim && !is_bool {
		concrete := if base_prim == .untyped_int {
			types.Prim.int
		} else if base_prim == .untyped_float {
			types.Prim.f64
		} else {
			base_prim
		}
		cast := ast_cast(code_ast, c.types_reg.add_primitive(concrete), arg_id, pos)
		return c.str_method_call(code_ast, cast, arg_scope, pos)
	}
	// `arg.str(context.@allocator)` structs/enums/unions/arrays/maps
	return c.str_method_call(code_ast, arg_id, arg_scope, pos)
}

// rewrite_string_inter desugars every `'... ${x} ...'` interpolation into a `__str_join` call
// over the rendered parts.
fn (c &Cat) rewrite_string_inter(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat rewrite_string_inter took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.string_inter_expr == u16(0) {
		return
	}
	did_rewrite := false
	original_len := code_ast.exprs.len
	const_strs := c.collect_const_strings(code_ast)
	for i := ast.ExprId(1); i < original_len; i++ {
		expr := code_ast.expr(i)
		if expr.kind != .string_inter {
			continue
		}
		if code_ast.sinter_data(expr).is_comptime {
			if c.comptime_string_inter_to_lit(code_ast, i, expr) {
				continue
			}
			if c.rewrite_state.in_passes && !c.rewrite_state.is_comptime_compile {
				code_ast.errors << w.make_error(.cat, '(${@code.file}:${@code.line}) compile time `\${...}` only supports literals and `::` constants'@error,
					pos: expr.pos
				)
			}
			continue
		}
		c.facts.stats.desugar.string_inter_expr--
		did_rewrite = true
		scope_id := if code_ast.sinter_data(expr).scope_id != '' {
			code_ast.sinter_data(expr).scope_id
		} else {
			code_ast.scope_id
		}
		uses_context := false
		parts := []ast.ExprId{cap: 4, @allocator: code_ast.allocator}
		// indexes to keep track of the const interpolation process (`x.str(...)`, `__fmt_*`
		// <- allocates, `__str_join_and_free` frees)
		to_free := []int{@allocator: c.allocator}
		pending := strings.new_builder(64, c.allocator)
		if code_ast.sinter_data(expr).strs.len > 0 {
			pending.write_string(code_ast.sinter_data(expr).strs[0])
		}
		for j, part_id in code_ast.sinter_data(expr).exprs {
			spec := if j < int(code_ast.sinter_data(expr).fmts.len) { code_ast.sinter_data(expr).fmts[j] } else { '' }
			if spec != '' {
				if pending.len > 0 {
					parts << ast_literal(code_ast, .string, pending.clone(code_ast.allocator), expr.pos)
					pending.clear()
				}
				fc := c.make_format_call(code_ast, part_id, spec, scope_id, expr.pos)
				if fc.converted {
					to_free << parts.len
				}
				parts << fc.id
				uses_context = true
			} else {
				cs := c.const_string_or(code_ast, part_id, const_strs)
				if cs.hit {
					pending.write_string(cs.text)
				} else {
					if pending.len > 0 {
						parts << ast_literal(code_ast, .string, pending.clone(code_ast.allocator), expr.pos)
						pending.clear()
					}
					sc := c.to_string_expr(code_ast, part_id, scope_id, expr.pos)
					// const interpolation uses intermediate heap (except literals) that must be freed
					if sc.converted && code_ast.expr(sc.id).kind != .basic_lit {
						to_free << parts.len
					}
					parts << sc.id
					if sc.converted {
						uses_context = true
					}
				}
			}
			if j + 1 < int(code_ast.sinter_data(expr).strs.len) {
				pending.write_string(code_ast.sinter_data(expr).strs[j + 1])
			}
		}
		if pending.len > 0 || parts.len == 0 {
			parts << ast_literal(code_ast, .string, pending.clone(code_ast.allocator), expr.pos)
		}
		pending.free()
		// `@(<allocator>)` use joins to ensure the allocation is via `<allocator>`
		acc := if parts.len == 1 && code_ast.sinter_data(expr).at_expr == ast.c_nothing {
			parts[0]
		} else {
			c.make_str_join(code_ast, parts, to_free, code_ast.sinter_data(expr).at_expr, scope_id, expr.pos)
		}
		if acc != i {
			code_ast.set_expr(i, code_ast.expr(acc))
			code_ast.set_expr(acc, ast.Expr{kind: .mark})
		}
		parts.free()
		to_free.free()
		if uses_context {
			c.facts.code.has_context = true
		}
	}
	const_strs.free()
	if did_rewrite {
		// For resolving userland `${x.str()}` or any allocator method desugared
		c.fill_union_or_struct_init_defaults(code_ast)
	}
}

// is_typed_tid returns `true` when `tid` is a type that can be desugared.
fn (c &Cat) is_typed_tid(tid types.TypeId) bool {
	if tid <= 0 || c.types_reg.is_unknown(tid) {
		return false
	}
	kind := c.types_reg.kind_of(c.types_reg.unwrap_alias(tid))
	return kind != .deferred && kind != .tref && kind != .err && kind != .poly_param
}

// is_canonical_decimal returns `true` if `s` is exactly how an integer would print as if `X.str()` is called on it.
fn is_canonical_decimal(s string) bool {
	if s.len == u64(0) {
		return false
	}
	if s == '0' {
		return true
	}
	if s.at(0) == u8(48) { // `0`
		return false
	}
	for i := 0; i < int(s.len); i++ {
		ch := s.at(i)
		if ch < u8(48) || ch > u8(57) {
			return false
		}
	}
	return true
}

fn literal_to_str(e ast.Expr) ?string {
	if e.data.lit.lit_kind == .string || e.data.lit.lit_kind == .bool {
		return e.data.lit.value
	}
	if e.data.lit.lit_kind == .integer && is_canonical_decimal(e.data.lit.value) {
		return e.data.lit.value
	}
	return none
}

// collect_const_strings collects the string `::` constants of the program and every merged
// module, keyed by `<scope>.<ident>`.
// TODO: this should be done on a higher level together with some other loop already iterating...
fn (c &Cat) collect_const_strings(code_ast &ast.Ast) #[string]string {
	m := #[string]string{@allocator: c.allocator}
	c.collect_const_strings_in(code_ast, code_ast.body, m)
	for _, mod in c.facts.modules {
		c.collect_const_strings_in(mod.code_ast, mod.code_ast.body, m)
	}
	return m
}

// collect_const_strings_in collects the string `::` constants of `body` into `m`.
fn (c &Cat) collect_const_strings_in(code_ast &ast.Ast, body []ast.StmtId, m #[string]string) {
	for _, sid in body {
		s := code_ast.stmt(sid)
		if s.kind != .decl || !s.data.decl.hints.has(.const) || s.data.decl.value == ast.c_nothing {
			continue
		}
		v := code_ast.expr(s.data.decl.value)
		if v.kind != .basic_lit {
			continue
		}
		val := literal_to_str(v) or { continue }
		m[c.facts.intern('${s.data.decl.scope_id}.${s.data.decl.ident}'@(c.allocator))] = val
	}
}

// const_string_of returns the compile time string `part_id` names, if it names one.
fn (c &Cat) const_string_of(code_ast &ast.Ast, part_id ast.ExprId, const_strs #[string]string) ?string {
	pe := code_ast.expr(part_id)
	if pe.kind == .basic_lit {
		return literal_to_str(pe)
	}
	if pe.kind == .ident {
		// Walk parent scopes so idents in nested scopes (e.g. `$if` bodies) resolve
		sid := pe.data.ident.scope_id
		for {
			key := '${sid}.${pe.data.ident.value}'@(c.allocator)
			hit := key in const_strs
			val := if hit { const_strs[key] } else { '' }
			c.allocator.free(key.str)
			if hit {
				return val
			}
			if !sid.contains('.') {
				break
			}
			sid = facts.parent_scope_id(sid)
		}
		return none
	}
	if pe.kind == .member {
		// `<module>.<const>` (also nested `<a>.<b>.<const>`)
		path := code_ast.member_ident_path(part_id, c.allocator) or { return none }
		key := '${w.c_global_ident}.${path}'@(c.allocator)
		c.allocator.free(path.str)
		hit := key in const_strs
		val := if hit { const_strs[key] } else { '' }
		c.allocator.free(key.str)
		if hit {
			return val
		}
	}
	return none
}

// comptime_resolve_string_inter returns the text of `sil` if every `${...}` part is a literal
// or a `::` constant.
fn (c &Cat) comptime_resolve_string_inter(code_ast &ast.Ast, sil ast.Expr) ?string {
	const_strs := c.collect_const_strings(code_ast)
	defer {
		const_strs.free()
	}
	text := if code_ast.sinter_data(sil).strs.len > 0 { code_ast.sinter_data(sil).strs[0] } else { '' }
	owned := false
	for j, part_id in code_ast.sinter_data(sil).exprs {
		if j < code_ast.sinter_data(sil).fmts.len && code_ast.sinter_data(sil).fmts[j] != '' {
			if owned {
				c.allocator.free(text.str)
			}
			return none
		}
		part := c.const_string_of(code_ast, part_id, const_strs) or {
			if owned {
				c.allocator.free(text.str)
			}
			return none
		}
		tail := if j + 1 < code_ast.sinter_data(sil).strs.len { code_ast.sinter_data(sil).strs[j + 1] } else { '' }
		next := '${text}${part}${tail}'@(c.allocator)
		if owned {
			c.allocator.free(text.str)
		}
		text = next
		owned = true
	}
	if !owned {
		return text.clone(c.allocator)
	}
	return text
}

// comptime_string_inter_to_lit replaces the `'...'@comptime` at `id` with a string literal.
fn (c &Cat) comptime_string_inter_to_lit(code_ast &ast.Ast, id ast.ExprId, sil ast.Expr) bool {
	resolved := c.comptime_resolve_string_inter(code_ast, sil) or { return false }
	text := resolved.clone(code_ast.allocator)
	c.allocator.free(resolved.str)
	c.facts.stats.desugar.string_inter_expr--
	code_ast.set_expr(id, ast.Expr{
		kind: .basic_lit
		pos:  sil.pos
		data: ast.ExprData{
			lit: ast.BasicLitData{
				lit_kind: .string
				value:    text
				delim:    code_ast.sinter_data(sil).delim
			}
		}
	})
	return true
}

// comptime_marked_string_inters_to_lits replace all resolvable `@comptime` interpolations in `code_ast` with string literals.
fn (c &Cat) comptime_marked_string_inters_to_lits(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat comptime_marked_string_inters_to_lits took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if c.facts.stats.desugar.string_inter_expr == u16(0) {
		return
	}
	original_len := code_ast.exprs.len
	for i := ast.ExprId(1); i < original_len; i++ {
		expr := code_ast.exprs[i]
		if expr.kind != .string_inter || !code_ast.sinter_data(expr).is_comptime {
			continue
		}
		c.comptime_string_inter_to_lit(code_ast, i, expr)
	}
}

// make_str_join joins `parts` into one `string` via the `__str_join` builtin, or via
// `__str_join_and_free` when `to_free` names parts holding intermediate allocations.
fn (c &Cat) make_str_join(code_ast &ast.Ast, parts []ast.ExprId, to_free []int, alloc_id ast.ExprId, scope_id string, pos w.Pos) ast.ExprId {
	c.facts.code.has_context = true
	alloc := if alloc_id != ast.c_nothing {
		alloc_id
	} else {
		c.ctx_allocator_expr(code_ast, scope_id, pos)
	}
	string_tid := c.types_reg.tid_string()
	arr := code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				is_fixed: true
				tid:      c.types_reg.add_fixed_array(string_tid, parts.len, ast.c_nothing)
				exprs:    parts.clone(code_ast.allocator)
			}
		}
	})
	if to_free.len == 0 {
		args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		args << arr
		args << alloc
		return ast_fn_call(code_ast, c_str_join_fn, args, scope_id, pos)
	}
	to_free_ids := []ast.ExprId{cap: to_free.len, @allocator: code_ast.allocator}
	for _, idx in to_free {
		to_free_ids << ast_literal(code_ast, .integer, '${idx}'@(code_ast.allocator), pos)
	}
	to_free_arr := code_ast.make_expr(ast.Expr{
		kind: .array_init
		pos:  pos
		data: ast.ExprData{
			array_ini: ast.ArrayInitData{
				is_fixed: true
				tid:      c.types_reg.add_fixed_array(c.types_reg.add_primitive(.int), to_free.len, ast.c_nothing)
				exprs:    to_free_ids
			}
		}
	})
	args := []ast.ExprId{cap: 3, @allocator: code_ast.allocator}
	args << arr
	args << to_free_arr
	args << alloc
	return ast_fn_call(code_ast, c_str_join_and_free_fn, args, scope_id, pos)
}

// to_string_expr converts `part_id` to a `string`. `ToStringExprRetRes.converted` is `true` when a
// conversion was generated in `code_ast`.
// NOTE: port: W has no tuples
fn (c &Cat) to_string_expr(code_ast &ast.Ast, part_id ast.ExprId, scope_id string, pos w.Pos) ToStringExprRetRes {
	conv := c.stringify_expr(code_ast, part_id, scope_id, pos)
	return ToStringExprRetRes{id: conv, converted: conv != part_id}
}

// FmtSpec is a parsed `[-][0][width][.prec][kind]` interpolation format specifier.
struct FmtSpec {
	left  bool
	zero  bool
	width int
	prec  int = -1 // -1 = unset
	kind  u8 // type letter (`d`, `x`, `f`, ...), 0 == absent
}

// ConstStr is a `const_string_or` result. NOTE: a struct because W has no `else if x := ...`.
struct ConstStr {
	hit  bool
	text string
}

// const_string_or returns the compile time string `part_id` names, `ConstStr.hit` = `false`
// when it names none.
fn (c &Cat) const_string_or(code_ast &ast.Ast, part_id ast.ExprId, const_strs #[string]string) ConstStr {
	text := c.const_string_of(code_ast, part_id, const_strs) or { return ConstStr{} }
	return ConstStr{hit: true, text: text}
}

struct ToStringExprRetRes {
	id        ast.ExprId // the string expression
	converted bool // `true` when a conversion was generated
}

struct MakeFormatCallRetRes {
	id        ast.ExprId // the string expression
	converted bool // `true` when a conversion was generated
}

// parse_fmt_spec parses `[-][0][width][.prec][kind]` into a `FmtSpec`.
fn parse_fmt_spec(spec string) FmtSpec {
	left := false
	zero := false
	width := 0
	prec := -1
	kind := u8(0)
	i := 0
	n := int(spec.len)
	if i < n && spec.at(i) == `-` {
		left = true
		i++
	}
	if i < n && spec.at(i) == `0` {
		zero = true
		i++
	}
	for i < n && spec.at(i) >= `0` && spec.at(i) <= `9` {
		width = width * 10 + int(spec.at(i) - `0`)
		i++
	}
	if i < n && spec.at(i) == `.` {
		i++
		p := 0
		for i < n && spec.at(i) >= `0` && spec.at(i) <= `9` {
			p = p * 10 + int(spec.at(i) - `0`)
			i++
		}
		prec = p
	}
	if i < n {
		kind = spec.at(i)
	}
	return FmtSpec{left: left, zero: zero, width: width, prec: prec, kind: kind}
}

// make_format_call desugars `${expr:spec}` into a `__fmt_*` (builtin) call.
// `MakeFormatCallRetRes.converted` is `true` if the call result is a temp W allocation that must be freed.
// NOTE: port: W has no tuples
fn (c &Cat) make_format_call(code_ast &ast.Ast, part_id ast.ExprId, spec string, scope_id string, pos w.Pos) MakeFormatCallRetRes {
	fs := parse_fmt_spec(spec)
	if fs.kind == `c` {
		arg := ast_cast(code_ast, c.types_reg.add_primitive(.u32), part_id, pos)
		args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
		args << arg
		args << c.ctx_allocator_expr(code_ast, scope_id, pos)
		return MakeFormatCallRetRes{id: ast_fn_call(code_ast, c_fmt_char_fn, args, scope_id, pos), converted: true}
	}
	width_s := '${fs.width}'@(code_ast.allocator)
	if fs.kind == `d` {
		arg := ast_cast(code_ast, c.types_reg.add_primitive(.i64), part_id, pos)
		args := []ast.ExprId{cap: 5, @allocator: code_ast.allocator}
		args << arg
		args << ast_literal(code_ast, .integer, width_s, pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.left), pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.zero), pos)
		args << c.ctx_allocator_expr(code_ast, scope_id, pos)
		return MakeFormatCallRetRes{id: ast_fn_call(code_ast, c_fmt_int_fn, args, scope_id, pos), converted: true}
	}
	if fs.kind == `x` || fs.kind == `X` || fs.kind == `o` || fs.kind == `b` {
		base := if fs.kind == `o` {
			8
		} else if fs.kind == `b` {
			2
		} else {
			16
		}
		arg := ast_cast(code_ast, c.types_reg.add_primitive(.u64), part_id, pos)
		args := []ast.ExprId{cap: 7, @allocator: code_ast.allocator}
		args << arg
		args << ast_literal(code_ast, .integer, '${base}'@(code_ast.allocator), pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.kind == `X`), pos)
		args << ast_literal(code_ast, .integer, width_s, pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.left), pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.zero), pos)
		args << c.ctx_allocator_expr(code_ast, scope_id, pos)
		return MakeFormatCallRetRes{id: ast_fn_call(code_ast, c_fmt_uint_fn, args, scope_id, pos), converted: true}
	}
	if fs.kind == `f` || fs.kind == `e` {
		prec := if fs.prec < 0 { 6 } else { fs.prec }
		arg := ast_cast(code_ast, c.types_reg.add_primitive(.f64), part_id, pos)
		args := []ast.ExprId{cap: 6, @allocator: code_ast.allocator}
		args << arg
		args << ast_literal(code_ast, .integer, '${prec}'@(code_ast.allocator), pos)
		args << ast_literal(code_ast, .integer, width_s, pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.left), pos)
		args << ast_literal(code_ast, .bool, bool_lit_text(fs.zero), pos)
		args << c.ctx_allocator_expr(code_ast, scope_id, pos)
		fn_name := if fs.kind == `e` { c_fmt_f64_exp_fn } else { c_fmt_f64_fn }
		return MakeFormatCallRetRes{id: ast_fn_call(code_ast, fn_name, args, scope_id, pos), converted: true}
	}
	sc := c.to_string_expr(code_ast, part_id, scope_id, pos)
	// const interpolation uses intermediate heap (except literals) that must be freed (`__fmt_str_and_free`)
	frees_inner := sc.converted && code_ast.expr(sc.id).kind != .basic_lit
	fn_name := if frees_inner { c_fmt_str_and_free_fn } else { c_fmt_str_fn }
	args := []ast.ExprId{cap: 6, @allocator: code_ast.allocator}
	args << sc.id
	args << ast_literal(code_ast, .integer, width_s, pos)
	args << ast_literal(code_ast, .bool, bool_lit_text(fs.left), pos)
	args << ast_literal(code_ast, .bool, bool_lit_text(fs.zero), pos)
	args << ast_literal(code_ast, .bool, bool_lit_text(fs.zero && c.is_number_expr(code_ast, part_id, scope_id)), pos)
	args << c.ctx_allocator_expr(code_ast, scope_id, pos)
	return MakeFormatCallRetRes{id: ast_fn_call(code_ast, fn_name, args, scope_id, pos), converted: true}
}

// is_number_expr returns `true` if `id` is a (non reference) integer or float value.
fn (c &Cat) is_number_expr(code_ast &ast.Ast, id ast.ExprId, scope_id string) bool {
	t := c.infer.infer_type_from_expr(code_ast, scope_id, id) or { return false }
	rec := c.types_reg.get(c.facts.resolve_type(t, scope_id, ptr: false, alias: true))
	return rec.kind == .primitive && rec.refs == 0 && types.prim_is_number(rec.data.prim.prim)
}

// bool_lit_text returns the literal text of `b`.
fn bool_lit_text(b bool) string {
	if b {
		return 'true'
	}
	return 'false'
}

// is_runtime_only_stmt returns `true` for a statement that only matters at run time (an `assert`
// or a print call).
fn is_runtime_only_stmt(code_ast &ast.Ast, sid ast.StmtId) bool {
	s := code_ast.stmt(sid)
	if s.kind == .assert_stmt {
		return true
	}
	if s.kind == .expr_stmt {
		e := code_ast.expr(s.data.es.expr)
		if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .ident {
				return w.is_print_ident(callee.data.ident.value)
			}
		}
	}
	return false
}

// needs_str_methods returns `true` when the program references a `str()` method.

// sbw writes interpolated temp `s` to `bld` and frees it (generator writes only).
fn sbw(bld &strings.Builder, s string) {
	bld.write_string(s)
	context.@allocator.free(s.str)
}

// check_custom_str_methods records the receiver idents that declare their own `str()`.
fn (c &Cat) check_custom_str_methods(code_ast &ast.Ast) {
	c.check_custom_str_methods_in(code_ast, code_ast)
	for _, m in c.facts.modules {
		if m.alias_name == w.c_builtin_ident {
			continue
		}
		c.check_custom_str_methods_in(code_ast, m.code_ast)
	}
}

fn (c &Cat) check_custom_str_methods_in(code_ast &ast.Ast, decl_ast &ast.Ast) {
	for _, sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind != .decl {
			continue
		}
		value := decl_ast.expr(stmt.data.decl.value)
		if value.kind != .fn_expr {
			continue
		}
		if !decl_ast.fn_data(value).is_method || decl_ast.fn_data(value).value != w.c_str_method {
			continue
		}
		// params[0] is the receiver and the last param must be a `mem.Allocator`.
		np := decl_ast.fn_data(value).params.len
		ok := np >= 2 && c.types_reg.bare_ident(c.types_reg.unwrap_alias(decl_ast.fn_data(value).params[np - 1].tid)) == w.c_allocator_ident
		if !ok {
			c.error_type(code_ast, '(${@code.file}:${@code.line}) `str` method must take a `${w.c_mem_allocator}` as its last argument'@error,
				pos: value.pos
			)
			continue
		}
		if np > 0 {
			c.user_str_idents[c.types_reg.bare_ident(decl_ast.fn_data(value).params[0].tid)] = true
		}
	}
}

fn needs_str_methods(code_ast &ast.Ast) bool {
	for i := ast.ExprId(1); i < code_ast.exprs.len; i = i + 1 {
		e := code_ast.expr(i)
		if e.kind == .string_inter {
			return true
		}
		if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .ident && w.is_print_ident(callee.data.ident.value) {
				return true
			}
			if callee.kind == .member && callee.data.ident.value == w.c_str_method {
				return true
			}
		}
	}
	return false
}

// modules_need_str_methods returns `true` when an imported module references an overwrite of the magic `str()` method.
fn (c &Cat) modules_need_str_methods() bool {
	// OPTIMIZE: do not run if already checked...
	for _, m in c.facts.modules {
		if m.alias_name == '' {
			continue
		}
		if needs_str_methods(m.code_ast) {
			return true
		}
	}
	return false
}

// ctx_allocator_expr returns a `context.@allocator` expression.
fn (c &Cat) ctx_allocator_expr(code_ast &ast.Ast, scope_id string, pos w.Pos) ast.ExprId {
	ctx := code_ast.make_expr(ast.Expr{kind: .context_expr, pos: pos})
	return ast_member(code_ast, ctx, w.c_at_allocator_key, scope_id, pos)
}

// str_method_call returns `<arg>.str(context.@allocator)`.
fn (c &Cat) str_method_call(code_ast &ast.Ast, arg_id ast.ExprId, arg_scope string, pos w.Pos) ast.ExprId {
	member := ast_member(code_ast, arg_id, w.c_str_method, arg_scope, pos)
	args := []ast.ExprId{cap: 2, @allocator: code_ast.allocator}
	args << arg_id
	args << c.ctx_allocator_expr(code_ast, arg_scope, pos)
	return ast_call(code_ast, member, args, arg_scope, pos)
}

fn (c &Cat) has_user_str(receiver_ident string, scope_id string) bool {
	if receiver_ident in c.user_str_idents {
		return true
	}
	if c.rewrite_state.is_comptime_compile || receiver_ident in c.comptime_only_strs {
		// A comptime compile uses *throwaway* AST...
		return false
	}
	skey := '${scope_id}.${receiver_ident}'
	scoped := c.facts.find_in_scope(w.c_str_method, skey).found()
	context.@allocator.free(skey.str)
	if scoped {
		return true
	}
	gkey := '${w.c_global_ident}.${receiver_ident}'
	found := c.facts.find_in_scope(w.c_str_method, gkey).found()
	context.@allocator.free(gkey.str)
	return found
}

// has_generated_fn returns `true` if `fn_ident` is (already) declared in `scope_id` or in `global`.
// See also: `has_user_str`
fn (c &Cat) has_generated_fn(fn_ident string, scope_id string) bool {
	if c.rewrite_state.is_comptime_compile || fn_ident in c.comptime_only_fns {
		// A comptime compile uses *throwaway* AST...
		return false
	}
	if c.facts.find_in_scope(fn_ident, scope_id).found() {
		return true
	}
	return c.facts.find_in_scope(fn_ident, w.c_global_ident).found()
}

// generate_str_methods writes the implicit `str()` methods the program demands and merges them.
fn (c &Cat) generate_str_methods(code_ast &ast.Ast) {
	$if @d.time_cat || @d.time_all {
		sw := time.new_stopwatch()
		defer(fn) {
			eprintln('${c.wtrace.indent('*')} cat generate_str_methods took ${sw.elapsed().debug().all_after('ion: ')}')
		}
	}
	if code_ast.kind == .module {
		return
	}
	c.check_custom_str_methods(code_ast)
	if code_ast.has_errors() {
		return
	}
	if !c.is_merged(w.c_mem_module) {
		return
	}
	if !needs_str_methods(code_ast) && !c.modules_need_str_methods() {
		return
	}
	scope_id := code_ast.scope_id
	c.str_demanded.free()
	c.str_demanded = c.collect_str_demanded(code_ast)
	c.module_fixed_scopes.clear()
	c.module_fixed_tids.clear()

	bld := strings.new_builder(1024, context.@allocator)
	sbw(bld, '\$import ${w.c_mem_module}\n'@(context.@allocator))
	for _, prim in c_str_elem_primitives {
		c.gen_value_array_str(bld, prim, scope_id)
	}

	ct := c.collect_container_str_types(code_ast, scope_id)
	defer {
		ct.free()
	}
	for _, mtid in ct.maps {
		c.gen_map_str(bld, mtid, scope_id)
	}
	for _, atid in ct.arrays {
		elem := c.types_reg.get(atid).data.wrap.value_type
		if c.types_reg.is_ref(elem) {
			c.gen_ref_array_str(bld, elem, scope_id)
			continue
		}
		c.gen_value_array_str(bld, c.types_reg.ident(elem), scope_id)
	}
	for _, ftid in ct.fixed {
		c.gen_fixed_array_str(bld, ftid, scope_id)
	}

	c.gen_decls_str(bld, code_ast, scope_id)

	source := bld.clone(context.@allocator)
	bld.free()
	if int(source.len) > c_gen_str_preamble_len {
		parsed := c.lex_parse_and_merge(code_ast, w.Input{source: source, type: .code},
			reset_key:  code_ast.scope_id
			label:      '<auto-generated magic str methods>'
			copy_facts: true
		)

		// the generated source starts with `$import mem`, which merges like a `$load` and leaves no statement
		// NOTE: port: the port's parser knows the `$import`s of what it parses, the host's `facts.all_imports`
		ids := c.merge_loaded(code_ast, parsed)
		c.mark_automagic_str_input(code_ast, ids)
		new_body := []ast.StmtId{cap: ids.len + code_ast.body.len, @allocator: code_ast.allocator}
		for _, id in ids {
			new_body << id
		}
		for _, id in code_ast.body {
			new_body << id
		}
		code_ast.body.free()
		code_ast.body = new_body
		c.resolve_types_stmts(code_ast, ids, scope_id)
		ids.free()
	}
	context.@allocator.free(source.str)

	// `str()` for imported/builtin types
	mod_aliases := c.module_aliases_importers_first()
	defer {
		mod_aliases.free()
	}
	for _, mk in mod_aliases {
		ids := c.generate_module_str_methods(code_ast, mk, c.facts.modules[mk].alias_name)
		ids.free()
	}
	// Temporaries used for this comptime compile only
	c.comptime_only_strs.clear()
	c.comptime_only_fns.clear()
}

fn (c &Cat) collect_str_demanded(code_ast &ast.Ast) #[string]bool {
	demanded := #[string]bool{@allocator: c.allocator}
	for _, sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt.kind == .struct_decl {
			demanded[code_ast.struct_decl_data(stmt).ident] = true
		} else if stmt.kind == .enum_decl {
			demanded[code_ast.enum_decl_data(stmt).ident] = true
		}
	}
	c.collect_str_demand(code_ast, true, demanded)
	for _, tmpl in c.decls.poly_templates {
		if !tmpl.demands_str {
			continue
		}
		if c.rewrite_state.is_comptime_compile && tmpl.baked.len == 0 {
			continue
		}
		demanded[w.c_typeinfo_ident] = true
		break
	}
	for _, m in c.facts.modules {
		c.collect_str_demand(m.code_ast, false, demanded)
	}
	for {
		before := demanded.len
		c.expand_str_demand(code_ast, code_ast, code_ast.scope_id, demanded)
		for _, m in c.facts.modules {
			// the merged `builtin` module (alias '') is in the global scope
			mscope := if m.alias_name == '' {
				w.c_global_ident
			} else {
				c.facts.intern('${w.c_global_ident}.${m.alias_name}'@(c.allocator))
			}
			c.expand_str_demand(code_ast, m.code_ast, mscope, demanded)
		}
		if demanded.len == before {
			break
		}
	}
	return demanded
}

// template_demands_typeinfo_str returns `true` if the template "stringify" a `$typeof` value.
fn (c &Cat) template_demands_typeinfo_str(code_ast &ast.Ast) bool {
	typeof_idents := #[string]bool{@allocator: c.allocator}
	defer {
		typeof_idents.free()
	}
	for i := ast.StmtId(1); i < code_ast.stmts.len; i = i + 1 {
		s := code_ast.stmt(i)
		if s.kind == .decl && c.is_typeof_value(code_ast, s.data.decl.value, typeof_idents) {
			typeof_idents[s.data.decl.ident] = true
		}
	}
	for i := ast.ExprId(1); i < code_ast.exprs.len; i = i + 1 {
		e := code_ast.expr(i)
		if e.kind == .member {
			if e.data.ident.value == w.c_str_method && c.is_typeof_value(code_ast, e.data.ident.left, typeof_idents) {
				return true
			}
			continue
		}
		if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .ident && w.is_print_ident(callee.data.ident.value) && e.data.call.exprs.len == 1
				&& c.is_typeof_value(code_ast, e.data.call.exprs[0], typeof_idents) {
				return true
			}
			continue
		}
		if e.kind == .string_inter {
			for _, part in code_ast.sinter_data(e).exprs {
				if c.is_typeof_value(code_ast, part, typeof_idents) {
					return true
				}
			}
		}
	}
	return false
}

// is_typeof_value returns `true` if `expr_id` is a `$typeof(...)`
fn (c &Cat) is_typeof_value(code_ast &ast.Ast, expr_id ast.ExprId, typeof_idents #[string]bool) bool {
	if expr_id == ast.c_nothing {
		return false
	}
	e := code_ast.expr(expr_id)
	if e.kind == .comptime_expr {
		return e.data.ct.ct_ident == .typeof
	}
	if e.kind == .ident {
		return e.data.ident.value in typeof_idents
	}
	if e.kind == .member {
		return c.is_typeof_value(code_ast, e.data.ident.left, typeof_idents)
	}
	if e.kind == .group {
		return c.is_typeof_value(code_ast, e.data.group.left, typeof_idents)
	}
	return false
}

fn (c &Cat) collect_str_demand(code_ast &ast.Ast, with_inits bool, demanded #[string]bool) {
	for i := ast.ExprId(1); i < code_ast.exprs.len; i = i + 1 {
		k := code_ast.expr_kind(i)
		if k != .struct_init && k != .member && k != .call && k != .string_inter {
			continue
		}
		e := code_ast.expr(i)
		if e.kind == .struct_init {
			if with_inits {
				demanded[e.data.struct_ini.value] = true
			}
			continue
		}
		if e.kind == .member {
			if e.data.ident.value == w.c_str_method {
				c.add_str_demand(code_ast, e.data.ident.left, e.data.ident.scope_id, demanded)
			}
			continue
		}
		if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .ident && w.is_print_ident(callee.data.ident.value) && e.data.call.exprs.len == 1 {
				c.add_str_demand(code_ast, e.data.call.exprs[0], e.data.call.scope_id, demanded)
			}
			continue
		}
		if e.kind == .string_inter {
			for _, part in code_ast.sinter_data(e).exprs {
				c.add_str_demand(code_ast, part, code_ast.sinter_data(e).scope_id, demanded)
			}
		}
	}
}

fn (c &Cat) add_str_demand(code_ast &ast.Ast, expr_id ast.ExprId, scope_id string, demanded #[string]bool) {
	if expr_id == ast.c_nothing {
		return
	}
	key := if scope_id != '' { scope_id } else { w.c_global_ident }
	t := c.infer.infer_type_from_expr(code_ast, key, expr_id) or { return }
	c.add_type_str_demand(code_ast, c.facts.resolve_type(t, key), key, demanded)
}

fn (c &Cat) add_type_str_demand(code_ast &ast.Ast, tid types.TypeId, scope_id string, demanded #[string]bool) {
	base := c.types_reg.unwrap_alias(c.types_reg.with_refs(tid, 0))
	rec := c.types_reg.get(base)
	if rec.kind == .array {
		c.add_type_str_demand(code_ast, rec.data.wrap.value_type, scope_id, demanded)
		return
	}
	if rec.kind == .fixed_array {
		c.add_type_str_demand(code_ast, rec.data.fa.value_type, scope_id, demanded)
		return
	}
	if rec.kind == .map_type {
		c.add_type_str_demand(code_ast, rec.data.mp.key_type, scope_id, demanded)
		c.add_type_str_demand(code_ast, rec.data.mp.value_type, scope_id, demanded)
		return
	}
	if rec.kind == .struct_type || rec.kind == .union_type || rec.kind == .enum_type || rec.kind == .deferred
		|| rec.kind == .tref {
		demanded[c.types_reg.bare_ident(base)] = true
	}
}

fn (c &Cat) expand_str_demand(code_ast &ast.Ast, decl_ast &ast.Ast, scope_id string, demanded #[string]bool) {
	for _, sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind != .struct_decl {
			continue
		}
		if decl_ast.struct_decl_data(stmt).ident !in demanded {
			continue
		}
		for _, f in decl_ast.struct_decl_data(stmt).struct_fields {
			if c.types_reg.is_ref(f.tid) {
				continue
			}
			c.add_type_str_demand(code_ast, c.facts.resolve_type(f.tid, scope_id), scope_id, demanded)
		}
	}
}

// module_array_str_elems returns the primitive/string array element idents the demanded
// struct fields of `body` need an array `str()` for.
fn (c &Cat) module_array_str_elems(decl_ast &ast.Ast, scope_id string) []string {
	elems := []string{@allocator: c.allocator}
	for _, sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind != .struct_decl {
			continue
		}
		if w.is_builtin_type_ident(decl_ast.struct_decl_data(stmt).ident) {
			continue
		}
		if decl_ast.struct_decl_data(stmt).ident !in c.str_demanded {
			continue
		}
		for _, f in decl_ast.struct_decl_data(stmt).struct_fields {
			resolved := c.types_reg.unwrap_alias(c.facts.resolve_type(f.tid, scope_id))
			if c.types_reg.kind_of(resolved) != .array {
				continue
			}
			elem := c.types_reg.unwrap_alias(c.types_reg.get(resolved).data.wrap.value_type)
			erec := c.types_reg.get(elem)
			// NOTE: port: `rune` is a type of its own, the host's is an alias of a primitive
			if erec.kind != .primitive && erec.kind != .string_type && erec.kind != .rune_type {
				continue
			}
			ident := c.types_reg.ident(elem)
			if ident !in elems {
				elems << ident
			}
		}
	}
	return elems
}

// StrContainerTypes contains container types generated for `str()` methods. (map keys = receiver ident).
// NOTE: port: W has no tuples (the host returns the three maps)
struct StrContainerTypes {
	maps   #[string]types.TypeId
	arrays #[string]types.TypeId
	fixed  #[string]types.TypeId
}

// new_str_container_types returns empty `StrContainerTypes` maps.
fn (c &Cat) new_str_container_types() StrContainerTypes {
	return StrContainerTypes{
		maps:   #[string]types.TypeId{@allocator: c.allocator}
		arrays: #[string]types.TypeId{@allocator: c.allocator}
		fixed:  #[string]types.TypeId{@allocator: c.allocator}
	}
}

// free frees the maps of `ct`.
fn (ct &StrContainerTypes) free() {
	ct.maps.free()
	ct.arrays.free()
	ct.fixed.free()
}

// module_container_str_types returns the map and fixed array types the `str()` methods of `decl_ast` need.
fn (c &Cat) module_container_str_types(code_ast &ast.Ast, decl_ast &ast.Ast, scope_id string) StrContainerTypes {
	ct := c.new_str_container_types()
	for _, sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind != .struct_decl {
			continue
		}
		if w.is_builtin_type_ident(decl_ast.struct_decl_data(stmt).ident)
			|| decl_ast.struct_decl_data(stmt).ident !in c.str_demanded {
			continue
		}
		for _, f in decl_ast.struct_decl_data(stmt).struct_fields {
			resolved := c.facts.resolve_type(f.tid, scope_id, ptr: false, alias: true)
			c.register_container_str(code_ast, resolved, scope_id, &ct)
		}
	}
	return ct
}

// generate_module_str_methods generates `str()` methods for module `alias_name`'s complex types.
// generate_module_str_methods returns the merged statement ids.
// NOTE: like the host, the methods merge into `code_ast` (the program) in the module's scope
fn (c &Cat) generate_module_str_methods(code_ast &ast.Ast, mk string, alias_name string) []ast.StmtId {
	// the merged `builtin` module (alias '') is in the global scope
	mod_scope := c.module_scope_id(mk)
	bld := strings.new_builder(256, context.@allocator)
	sbw(bld, '\$import ${w.c_mem_module}\n'@(context.@allocator))
	array_elems := c.module_array_str_elems(c.module_ast(mk), mod_scope)
	for _, elem_ident in array_elems {
		c.gen_value_array_str(bld, elem_ident, mod_scope)
	}
	array_elems.free()
	mod_types := c.module_container_str_types(code_ast, c.module_ast(mk), mod_scope)
	for fi, fscope in c.module_fixed_scopes {
		if w.scope_is(fscope, alias_name) {
			ftid := c.module_fixed_tids[fi]
			mod_types.fixed[c.fixed_array_str_receiver(ftid)] = ftid
		}
	}
	for _, ftid in mod_types.fixed {
		c.gen_fixed_array_str(bld, ftid, mod_scope)
	}
	for _, mtid in mod_types.maps {
		c.gen_map_str(bld, mtid, mod_scope)
	}
	mod_types.free()
	c.gen_decls_str(bld, c.module_ast(mk), mod_scope)

	source := bld.clone(context.@allocator)
	bld.free()
	if int(source.len) <= c_gen_str_preamble_len {
		context.@allocator.free(source.str)
		return []int{@allocator: c.allocator}
	}
	label := '<auto-generated magic str methods for module ${alias_name}>'
	parsed := c.lex_parse_and_merge(code_ast, w.Input{source: source, type: .code},
		reset_key:  mod_scope
		label:      label
		copy_facts: true
	)
	context.@allocator.free(label.str)

	// NOTE: port: `$import mem`, see `generate_str_methods`
	ids := c.merge_loaded(code_ast, parsed)
	c.mark_automagic_str_input(code_ast, ids)
	new_body := []ast.StmtId{cap: ids.len + code_ast.body.len, @allocator: code_ast.allocator}
	for _, id in ids {
		new_body << id
	}
	for _, id in code_ast.body {
		new_body << id
	}
	code_ast.body.free()
	code_ast.body = new_body
	c.resolve_types_stmts(code_ast, ids, mod_scope)
	context.@allocator.free(source.str)
	return ids
}

// generate_str_methods_for_comptime generates implicit `str()` methods for string interpolation in *throwaway* comptime AST.
// generate_str_methods_for_comptime returns the merged statement ids.
fn (c &Cat) generate_str_methods_for_comptime(code_ast &ast.Ast) []ast.StmtId {
	ids := []ast.StmtId{@allocator: code_ast.allocator}
	if !c.is_merged(w.c_mem_module) {
		return ids
	}
	scope_id := code_ast.scope_id
	saved_demanded := c.str_demanded.clone(c.allocator)
	saved_fixed_scopes := c.module_fixed_scopes
	saved_fixed_tids := c.module_fixed_tids
	c.module_fixed_scopes = []string{@allocator: c.allocator}
	c.module_fixed_tids = []types.TypeId{@allocator: c.allocator}

	saved_automagic := c.automagic_str_input_ids.clone(c.allocator)
	saved_rewrite := c.rewrite_state.is_comptime_compile
	c.rewrite_state.is_comptime_compile = true
	defer {
		c.str_demanded.free()
		c.str_demanded = saved_demanded
		c.module_fixed_scopes.free()
		c.module_fixed_scopes = saved_fixed_scopes
		c.module_fixed_tids.free()
		c.module_fixed_tids = saved_fixed_tids
		c.automagic_str_input_ids.free()
		c.automagic_str_input_ids = saved_automagic
		c.rewrite_state.is_comptime_compile = saved_rewrite
	}

	c.check_custom_str_methods(code_ast)
	if code_ast.has_errors() {
		return ids
	}
	c.str_demanded.free()
	c.str_demanded = c.collect_str_demanded(code_ast)
	bld := strings.new_builder(512, context.@allocator)
	sbw(bld, '\$import ${w.c_mem_module}\n'@(context.@allocator))

	for _, prim in c_str_elem_primitives {
		c.gen_value_array_str(bld, prim, scope_id)
	}

	ct := c.collect_container_str_types(code_ast, scope_id)
	defer {
		ct.free()
	}
	for _, mtid in ct.maps {
		c.gen_map_str(bld, mtid, scope_id)
	}
	for _, atid in ct.arrays {
		elem := c.types_reg.get(atid).data.wrap.value_type
		if c.types_reg.is_ref(elem) {
			c.gen_ref_array_str(bld, elem, scope_id)
			continue
		}
		c.gen_value_array_str(bld, c.types_reg.ident(elem), scope_id)
	}
	for _, ftid in ct.fixed {
		c.gen_fixed_array_str(bld, ftid, scope_id)
	}

	c.gen_decls_str(bld, code_ast, scope_id)
	source := bld.clone(context.@allocator)
	bld.free()
	if int(source.len) > c_gen_str_preamble_len {
		parsed := c.lex_parse_and_merge(code_ast, w.Input{source: source, type: .code},
			reset_key:  code_ast.scope_id
			label:      '<comptime auto-generated magic str methods>'
			copy_facts: true
		)

		// NOTE: port: `$import mem`, see `generate_str_methods`
		merged := c.merge_loaded(code_ast, parsed)
		c.mark_comptime_only(code_ast, merged)
		c.mark_automagic_str_input(code_ast, merged)
		new_body := []ast.StmtId{cap: merged.len + code_ast.body.len, @allocator: code_ast.allocator}
		for _, id in merged {
			new_body << id
			ids << id
		}
		for _, id in code_ast.body {
			new_body << id
		}
		code_ast.body.free()
		code_ast.body = new_body
		merged.free()
	}
	context.@allocator.free(source.str)
	// `str()` for demanded imported module types (e.g. inside poly instances baked into a module)
	mod_aliases := c.module_aliases_importers_first()
	defer {
		mod_aliases.free()
	}
	for _, mk in mod_aliases {
		mod_ids := c.generate_module_str_methods(code_ast, mk, c.facts.modules[mk].alias_name)

		c.mark_comptime_only(code_ast, mod_ids)
		for _, id in mod_ids {
			ids << id
		}
		mod_ids.free()
	}
	return ids
}

// mark_comptime_only marks the generated fns and `str()` methods `ids` as part of a *throwaway* comptime AST.
fn (c &Cat) mark_comptime_only(code_ast &ast.Ast, ids []ast.StmtId) {
	for _, id in ids {
		stmt := code_ast.stmt(id)
		if stmt.kind != .decl {
			continue
		}
		value := code_ast.expr(stmt.data.decl.value)
		if value.kind != .fn_expr {
			continue
		}
		if code_ast.fn_data(value).is_method && code_ast.fn_data(value).params.len > 0 {
			c.comptime_only_strs[c.types_reg.bare_ident(code_ast.fn_data(value).params[0].tid)] = true
		} else {
			c.comptime_only_fns[c.facts.intern_copy(stmt.data.decl.ident)] = true
		}
	}
}

// gen_decls_str writes `str()` methods for demanded types in `body`.
fn (c &Cat) gen_decls_str(bld &strings.Builder, decl_ast &ast.Ast, scope_id string) {
	for _, sid in decl_ast.body {
		stmt := decl_ast.stmt(sid)
		if stmt.kind == .struct_decl {
			if decl_ast.struct_decl_data(stmt).ident !in c.str_demanded {
				continue
			}
			// `@[foreign]` / `@[typedef]` = external C types
			// TODO: generate W `str()` for them also from what we see in W...
			is_c_type := decl_ast.struct_decl_data(stmt).attributes.has(w.c_attr_foreign) || decl_ast.struct_decl_data(stmt).attributes.has(w.c_attr_typedef)

			// `any` is a builtin type ident, but just a struct...
			is_plain := !w.is_builtin_type_ident(decl_ast.struct_decl_data(stmt).ident) || decl_ast.struct_decl_data(stmt).ident == w.c_builtin_any_ident
			if is_plain && !is_c_type {
				c.gen_struct_str(bld, decl_ast.struct_decl_data(stmt).ident, decl_ast.struct_decl_data(stmt).struct_fields, scope_id, decl_ast.struct_decl_data(stmt).is_union)
				c.gen_value_array_str(bld, decl_ast.struct_decl_data(stmt).ident, scope_id)

				if !decl_ast.struct_decl_data(stmt).attributes.has(w.c_attr_params) {
					c.gen_ptr_struct_str(bld, decl_ast.struct_decl_data(stmt).ident, decl_ast.struct_decl_data(stmt).struct_fields, scope_id, decl_ast.struct_decl_data(stmt).is_union)
					c.gen_ptr_array_str(bld, decl_ast.struct_decl_data(stmt).ident, scope_id)
				}
			}
			continue
		}
		if stmt.kind == .enum_decl {
			if decl_ast.enum_decl_data(stmt).ident !in c.str_demanded {
				continue
			}
			c.gen_enum_str(bld, decl_ast.enum_decl_data(stmt).ident, decl_ast.enum_decl_data(stmt).enum_fields, scope_id)
			c.gen_value_array_str(bld, decl_ast.enum_decl_data(stmt).ident, scope_id)
		}
	}
}

// struct_str_body generates the body of a struct/union `str()` method.
fn (c &Cat) struct_str_body(recv string, ident string, fields []ast.StructField, amp string, scope_id string, is_union bool) string {
	if is_union {
		// A union's "active" field is not known at compile time...
		// NOTE: heap copy so the caller can free the result like every other `str()` return in W
		return "  return '${amp}${ident}{...}'.clone(a)\n"
	}
	bld := strings.new_builder(256, context.@allocator)
	sbw(bld, '  __b := __sb_new(${w.c_builtin_context_ident}.${w.c_at_allocator_key})\n'@(context.@allocator))
	sbw(bld, "  __sb_write(&__b, '${amp}${ident} {')\n"@(context.@allocator))
	for _, f in fields {
		resolved0 := c.types_reg.unwrap_alias(c.facts.resolve_type(f.tid, scope_id))
		rec0 := c.types_reg.get(resolved0)
		resolved := if rec0.kind == .deferred {
			found := c.facts.find_type(rec0.data.named.ident, rec0.data.named.scope_id)
			if found > 0 {
				c.types_reg.unwrap_alias(c.facts.resolve_type(found, scope_id))
			} else {
				resolved0
			}
		} else {
			resolved0
		}
		rec := c.types_reg.get(resolved)
		sbw(bld, "  __sb_write(&__b, '\\n  ${f.ident}: ')\n"@(context.@allocator))
		if rec.kind == .string_type {
			bld.write_string("  __sb_write(&__b, '\\'')\n") // opening quote
			sbw(bld, '  __sb_write(&__b, ${recv}.${f.ident})\n'@(context.@allocator))
			bld.write_string("  __sb_write(&__b, '\\'')\n") // closing quote
		} else if rec.kind == .fn_type {
			bld.write_string("  __sb_write(&__b, '<fn>')\n") // TODO: should print... what exactly?
		} else if c.types_reg.is_ref(f.tid) || c.types_reg.is_ref(resolved) || rec.kind == .void_type {
			bld.write_string("  __sb_write(&__b, '<ptr>')\n") // TODO: nested pointer printing?
		} else {
			sbw(bld, '  __sb_write_indented_and_free(&__b, ${recv}.${f.ident}.${w.c_str_method}(${w.c_builtin_context_ident}.${w.c_at_allocator_key}))\n'@(context.@allocator))
		}
	}
	bld.write_string("  __sb_write(&__b, '\\n}')\n")
	sbw(bld, '  __r := __sb_finish(&__b, a)\n'@(context.@allocator))
	bld.write_string('  __sb_free(&__b)\n')
	bld.write_string('  return __r\n')
	out := bld.clone(context.@allocator)
	bld.free()
	return out
}

fn (c &Cat) gen_struct_str(bld &strings.Builder, ident string, fields []ast.StructField, scope_id string, is_union bool) {
	if c.has_user_str(ident, scope_id) {
		return
	}
	sbw(bld, 'fn (${c_gen_recv} ${ident}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n'@(context.@allocator))
	sbody := c.struct_str_body(c_gen_recv, ident, fields, '', scope_id, is_union)
	bld.write_string(sbody)
	context.@allocator.free(sbody.str)
	bld.write_string('}\n')
}

fn (c &Cat) gen_ptr_struct_str(bld &strings.Builder, ident string, fields []ast.StructField, scope_id string, is_union bool) {
	fn_ident := '${w.c_ptr_str_prefix}${ident}' // scratch
	defer {
		context.@allocator.free(fn_ident.str)
	}
	if c.has_generated_fn(fn_ident, scope_id) {
		return
	}
	sbw(bld, 'fn ${w.c_ptr_str_prefix}${ident}(${c_gen_recv} &${ident}, a ${w.c_mem_allocator}) string {\n'@(context.@allocator))
	// NOTE: heap copy so the caller can free the result, like every other `str()` return in W
	sbw(bld, "  if ${c_gen_recv} == nil { return 'nil'.clone(a) }\n"@(context.@allocator))
	sbody := c.struct_str_body(c_gen_recv, ident, fields, '&', scope_id, is_union)
	bld.write_string(sbody)
	context.@allocator.free(sbody.str)
	bld.write_string('}\n')
}

fn (c &Cat) gen_value_array_str(bld &strings.Builder, elem_ident string, scope_id string) {
	receiver := c.facts.intern('[]${elem_ident}'@(c.allocator))
	// an instance element's array is demanded by both the demand walk and the instance's
	// own `str()` generation - one method per receiver and merge pass
	if c.has_user_str(receiver, scope_id) {
		return
	}
	if elem_ident == w.c_builtin_string_ident {
		elem := '${c_gen_recv}[i]'@(context.@allocator)
		c.write_array_str(bld, receiver, elem, true)
		context.@allocator.free(elem.str)
		return
	}
	// NOTE: `__el` is a local element because a method call *directly* on an index receiver (`it[i].str()`) is flaky / fragile in the VM...
	elem := '__el.${w.c_str_method}(context.${w.c_at_allocator_key})'@(context.@allocator)
	c.write_array_str(bld, receiver, elem, false)
	context.@allocator.free(elem.str)
}

// module_aliases_importers_first returns modules before their imports.
fn (c &Cat) module_aliases_importers_first() []string {
	aliases := c.facts.module_aliases(c.allocator)
	aliases.reverse_in_place()
	return aliases
}

// fixed_array_str_module_scope returns the scope id of the module that declares `ftid`'s
// element type, or `none`
fn (c &Cat) fixed_array_str_module_scope(ftid types.TypeId) ?string {
	rec := c.types_reg.get(ftid)
	resolved := c.facts.resolve_type(rec.data.fa.value_type, w.c_global_ident, alias: true)
	base := c.types_reg.get(c.types_reg.unwrap_alias(c.types_reg.with_refs(resolved, 0)))
	decl_scope_id := if base.kind == .struct_type || base.kind == .union_type {
		base.data.st.scope_id
	} else if base.kind == .enum_type {
		base.data.en.scope_id
	} else {
		''
	}
	if decl_scope_id == '' {
		return none
	}
	for _, m in c.facts.modules {
		if m.alias_name != '' && w.scope_is(decl_scope_id, m.alias_name) {
			return decl_scope_id
		}
	}
	return none
}

// fixed_array_str_receiver returns the `[N]T` receiver for a fixed array `str()` method.
fn (c &Cat) fixed_array_str_receiver(ftid types.TypeId) string {
	rec := c.types_reg.get(ftid)
	return c.facts.intern('[${rec.data.fa.len}]${c.types_reg.ident(rec.data.fa.value_type)}'@(c.allocator))
}

// gen_fixed_array_str generates a `[N]T` fixed array `str()` method.
fn (c &Cat) gen_fixed_array_str(bld &strings.Builder, ftid types.TypeId, scope_id string) {
	rec := c.types_reg.get(ftid)
	if rec.data.fa.len < 0 {
		// unresolved length
		return
	}
	receiver := c.fixed_array_str_receiver(ftid)
	// two interned TypeIds can name the same `[N]T` receiver - one method per receiver
	// and merge pass, like `gen_value_array_str`
	if c.has_user_str(receiver, scope_id) {
		return
	}
	elem := rec.data.fa.value_type
	if c.types_reg.is_ref(elem) {
		rel := c.ref_str_expr(elem, '__el')
		c.write_array_str(bld, receiver, rel, false)
		context.@allocator.free(rel.str)
		return
	}
	if c.types_reg.kind_of(c.types_reg.unwrap_alias(elem)) == .string_type {
		sel := '${c_gen_recv}[i]'@(context.@allocator)
		c.write_array_str(bld, receiver, sel, true)
		context.@allocator.free(sel.str)
		return
	}
	mel := '__el.${w.c_str_method}(context.${w.c_at_allocator_key})'@(context.@allocator)
	c.write_array_str(bld, receiver, mel, false)
	context.@allocator.free(mel.str)
}

// ref_str_expr returns the expression that converts `ident`, a `&T` array element or map value, to a string.
fn (c &Cat) ref_str_expr(elem types.TypeId, ident string) string {
	base := c.types_reg.unwrap_alias(c.types_reg.with_refs(elem, 0))
	rec := c.types_reg.get(base)
	if rec.kind == .struct_type || rec.kind == .union_type {
		return '${w.c_ptr_str_prefix}${c.types_reg.bare_ident(base)}(${ident}, context.${w.c_at_allocator_key})'
	}
	return '${c_ptr_str_fn}(&void(${ident}), context.${w.c_at_allocator_key})'@(context.@allocator)
}

// gen_ref_array_str generates `[]&T` array `str()` method.
fn (c &Cat) gen_ref_array_str(bld &strings.Builder, elem types.TypeId, scope_id string) {
	receiver := '[]${c.types_reg.ident(elem)}' // scratch
	defer {
		context.@allocator.free(receiver.str)
	}
	if c.has_user_str(receiver, scope_id) {
		return
	}
	rel := c.ref_str_expr(elem, '__el')
	c.write_array_str(bld, receiver, rel, false)
	context.@allocator.free(rel.str)
}

fn (c &Cat) gen_ptr_array_str(bld &strings.Builder, ident string, scope_id string) {
	receiver := '[]&${ident}' // scratch
	defer {
		context.@allocator.free(receiver.str)
	}
	if c.has_user_str(receiver, scope_id) {
		return
	}
	pel := '${w.c_ptr_str_prefix}${ident}(__el, context.${w.c_at_allocator_key})'
	c.write_array_str(bld, receiver, pel, false)
	context.@allocator.free(pel.str)
}

// write_array_str emits an array `str()` method.
fn (c &Cat) write_array_str(bld &strings.Builder, receiver string, elem string, borrowed_string bool) {
	sbw(bld, 'fn (${c_gen_recv} ${receiver}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n'@(context.@allocator))
	sbw(bld, '  __b := __sb_new(${w.c_builtin_context_ident}.${w.c_at_allocator_key})\n'@(context.@allocator))
	bld.write_string("  __sb_write(&__b, '[')\n")
	bld.write_string('  i := 0\n')
	sbw(bld, '  for i < ${c_gen_recv}.len {\n'@(context.@allocator))
	bld.write_string("    if i > 0 { __sb_write(&__b, ', ') }\n")
	if borrowed_string {
		bld.write_string("    __sb_write(&__b, '\\'')\n")
		sbw(bld, '    __sb_write(&__b, ${elem})\n'@(context.@allocator))
		bld.write_string("    __sb_write(&__b, '\\'')\n")
	} else {
		// NOTE: `__el` is a local element because a method call *directly* on an index receiver (`it[i].str()`) is flaky / fragile in the VM...
		sbw(bld, '    __el := ${c_gen_recv}[i]\n'@(context.@allocator))
		sbw(bld, '    __sb_write_and_free(&__b, ${elem})\n'@(context.@allocator))
	}
	bld.write_string('    i = i + 1\n')
	bld.write_string('  }\n')
	bld.write_string("  __sb_write(&__b, ']')\n")
	sbw(bld, '  __r := __sb_finish(&__b, a)\n'@(context.@allocator))
	bld.write_string('  __sb_free(&__b)\n')
	bld.write_string('  return __r\n}\n')
}

// write_map_str emits a `#[K]V` map `str()` method (format `#{k: v, ...}`).
fn (c &Cat) write_map_str(bld &strings.Builder, key_ident string, value_ident string, key_is_str bool, val_tid types.TypeId, scope_id string) {
	sbw(bld, 'fn (${c_gen_recv} #[${key_ident}]${value_ident}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n'@(context.@allocator))
	sbw(bld, '  __b := __sb_new(${w.c_builtin_context_ident}.${w.c_at_allocator_key})\n'@(context.@allocator))
	bld.write_string("  __sb_write(&__b, '#{')\n")
	bld.write_string('  __first := true\n')
	sbw(bld, '  for __k, __v in ${c_gen_recv} {\n'@(context.@allocator))
	bld.write_string("    if !__first { __sb_write(&__b, ', ') }\n")
	bld.write_string('    __first = false\n')
	c.write_map_str_key(bld, '__k', key_is_str)
	bld.write_string("    __sb_write(&__b, ': ')\n")
	c.write_map_str_value(bld, '__v', val_tid, scope_id)
	bld.write_string('  }\n')
	bld.write_string("  __sb_write(&__b, '}')\n")
	sbw(bld, '  __r := __sb_finish(&__b, a)\n'@(context.@allocator))
	bld.write_string('  __sb_free(&__b)\n')
	bld.write_string('  return __r\n}\n')
}

// write_map_str_key writes a map key (primitive or string) into the builder.
fn (c &Cat) write_map_str_key(bld &strings.Builder, ident string, is_str bool) {
	if is_str {
		bld.write_string("    __sb_write(&__b, '\\'')\n")
		sbw(bld, '    __sb_write(&__b, ${ident})\n'@(context.@allocator))
		bld.write_string("    __sb_write(&__b, '\\'')\n")
		return
	}
	sbw(bld, '    __sb_write_and_free(&__b, ${ident}.${w.c_str_method}(${w.c_builtin_context_ident}.${w.c_at_allocator_key}))\n'@(context.@allocator))
}

// write_map_str_value writes a map value into the builder.
fn (c &Cat) write_map_str_value(bld &strings.Builder, ident string, val_tid types.TypeId, scope_id string) {
	resolved := c.types_reg.unwrap_alias(c.facts.resolve_type(val_tid, scope_id, ptr: false, alias: true))
	base := c.types_reg.with_refs(resolved, 0)
	rec := c.types_reg.get(base)
	if !c.types_reg.is_ref(resolved) && rec.kind == .string_type {
		bld.write_string("    __sb_write(&__b, '\\'')\n")
		sbw(bld, '    __sb_write(&__b, ${ident})\n'@(context.@allocator))
		bld.write_string("    __sb_write(&__b, '\\'')\n")
		return
	}
	if c.types_reg.is_ref(resolved) {
		rel := c.ref_str_expr(resolved, ident)
		sbw(bld, '    __sb_write_and_free(&__b, ${rel})\n'@(context.@allocator))
		context.@allocator.free(rel.str)
		return
	}
	sbw(bld, '    __sb_write_and_free(&__b, ${ident}.${w.c_str_method}(${w.c_builtin_context_ident}.${w.c_at_allocator_key}))\n'@(context.@allocator))
}

// gen_map_str emits the `str()` method for a concrete `#[K]V` map type.
fn (c &Cat) gen_map_str(bld &strings.Builder, mtid types.TypeId, scope_id string) {
	if c.has_user_str(c.types_reg.ident(mtid), scope_id) {
		return
	}
	rec := c.types_reg.get(mtid)
	key_ident := c.types_reg.bare_ident(rec.data.mp.key_type)
	value_ident := c.types_reg.ident(rec.data.mp.value_type)
	key_is_str := c.types_reg.kind_of(c.types_reg.unwrap_alias(c.facts.resolve_type(rec.data.mp.key_type, scope_id, ptr: false, alias: true))) == .string_type
	c.write_map_str(bld, key_ident, value_ident, key_is_str, rec.data.mp.value_type, scope_id)
}

// is_map_str_key_type returns `true` for a map *key* that has a generated `str()`.
fn (c &Cat) is_map_str_key_type(tid types.TypeId) bool {
	if c.types_reg.is_ref(tid) {
		return false
	}
	rec := c.types_reg.get(c.types_reg.unwrap_alias(c.types_reg.with_refs(tid, 0)))
	return rec.kind == .primitive || rec.kind == .string_type || rec.kind == .enum_type
}

// is_map_str_value_type returns `true` for a map *value* that has a generated `str()`.
fn (c &Cat) is_map_str_value_type(tid types.TypeId) bool {
	if c.types_reg.is_ref(tid) {
		return true
	}
	rec := c.types_reg.get(c.types_reg.unwrap_alias(c.types_reg.with_refs(tid, 0)))
	return rec.kind == .primitive || rec.kind == .string_type || rec.kind == .struct_type || rec.kind == .enum_type || rec.kind == .array || rec.kind == .map_type || rec.kind == .fixed_array
}

// collect_str_convert_exprs returns exprs converted to strings.
fn (c &Cat) collect_str_convert_exprs(code_ast &ast.Ast) []ast.ExprId {
	out := []ast.ExprId{@allocator: code_ast.allocator}
	for i := ast.ExprId(1); i < code_ast.exprs.len; i = i + 1 {
		e := code_ast.expr(i)
		if e.kind == .string_inter {
			for _, id in code_ast.sinter_data(e).exprs {
				out << id
			}
			continue
		}
		if e.kind == .call {
			callee := code_ast.expr(e.data.call.left)
			if callee.kind == .ident && w.is_print_ident(callee.data.ident.value) {
				for _, id in e.data.call.exprs {
					out << id
				}
			} else if callee.kind == .member && callee.data.ident.value == w.c_str_method {
				out << callee.data.ident.left
			}
		}
	}
	return out
}

// collect_container_str_types returns the map, nested-array and fixed array types converted to strings.
fn (c &Cat) collect_container_str_types(code_ast &ast.Ast, scope_id string) StrContainerTypes {
	ct := c.new_str_container_types()
	convert_ids := c.collect_str_convert_exprs(code_ast)
	for _, id in convert_ids {
		key := c.expr_scope_id(code_ast, id) or { scope_id }
		t := c.infer.infer_type_from_expr(code_ast, key, id) or { continue }
		c.register_container_str(code_ast, c.facts.resolve_type(t, key, ptr: false, alias: true), key, &ct)
	}
	convert_ids.free()
	for _, sid in code_ast.body {
		stmt := code_ast.stmt(sid)
		if stmt.kind != .struct_decl || code_ast.struct_decl_data(stmt).ident !in c.str_demanded {
			continue
		}
		for _, f in code_ast.struct_decl_data(stmt).struct_fields {
			c.register_container_str(code_ast, c.facts.resolve_type(f.tid, scope_id, ptr: false, alias: true), scope_id, &ct)
		}
	}
	return ct
}

fn (c &Cat) register_container_str(code_ast &ast.Ast, tid types.TypeId, scope_id string, ct &StrContainerTypes) {
	if c.types_reg.is_ref(tid) {
		return
	}
	base := c.types_reg.unwrap_alias(c.types_reg.with_refs(tid, 0))
	rec := c.types_reg.get(base)
	if rec.kind == .array {
		elem := c.infer.map_concrete(rec.data.wrap.value_type, scope_id)
		eb := c.types_reg.unwrap_alias(c.types_reg.with_refs(elem, 0))
		ebrec := c.types_reg.get(eb)
		if c.types_reg.is_ref(elem) {
			if ebrec.kind != .struct_type && ebrec.kind != .union_type {
				atid := c.types_reg.add_array(elem)
				ct.arrays[c.types_reg.ident(atid)] = atid
			}
			return
		}
		if ebrec.kind == .array || ebrec.kind == .map_type || ebrec.kind == .fixed_array {
			atid := c.types_reg.add_array(elem)
			ct.arrays[c.types_reg.ident(atid)] = atid
			c.register_container_str(code_ast, elem, scope_id, ct)
		}
		return
	}
	if rec.kind == .fixed_array {
		ev := c.types_reg.get(c.types_reg.with_refs(rec.data.fa.value_type, 0))
		if (ev.kind == .deferred || ev.kind == .tref) && ev.data.named.poly_args.len > 0 {
			return
		}
		elem := c.infer.map_concrete(rec.data.fa.value_type, scope_id)
		// a `::` constant length folds here
		ftid := c.types_reg.add_fixed_array(elem, c.resolved_fixed_array_len(code_ast, rec), ast.c_nothing)

		if mod_scope := c.fixed_array_str_module_scope(ftid) {
			c.module_fixed_scopes << mod_scope
			c.module_fixed_tids << ftid
		} else {
			ct.fixed[c.fixed_array_str_receiver(ftid)] = ftid
		}
		c.register_container_str(code_ast, elem, scope_id, ct)
		return
	}
	if rec.kind == .map_type {
		kc := c.infer.map_concrete(rec.data.mp.key_type, scope_id)
		vc := c.infer.map_concrete(rec.data.mp.value_type, scope_id)
		if c.is_map_str_key_type(kc) && c.is_map_str_value_type(vc) {
			mtid := c.types_reg.add_map(kc, vc)
			ct.maps[c.types_reg.ident(mtid)] = mtid
		}
		c.register_container_str(code_ast, kc, scope_id, ct)
		c.register_container_str(code_ast, vc, scope_id, ct)
	}
}

fn (c &Cat) gen_enum_str(bld &strings.Builder, ident string, fields []ast.EnumFieldDecl, scope_id string) {
	if c.has_user_str(ident, scope_id) {
		return
	}
	sbw(bld, 'fn (${c_gen_recv} ${ident}) ${w.c_str_method}(a ${w.c_mem_allocator}) string {\n'@(context.@allocator))
	for _, f in fields {
		// NOTE: heap copy so the caller can free the result like every other `str()` return in W
		sbw(bld, "  if ${c_gen_recv} == ${ident}.${f.ident} { return '.${f.ident}'.clone(a) }\n"@(context.@allocator))
	}
	bld.write_string("  panic('unknown enum branch auto `.str()`, this should never happen')\n}\n")
}

// mark_automagic_str_input records the input id of the automagic `str` methods `ids`.
fn (c &Cat) mark_automagic_str_input(code_ast &ast.Ast, ids []ast.StmtId) {
	if ids.len > 0 {
		c.automagic_str_input_ids[int(code_ast.stmt(ids[0]).pos.input_id)] = true
	}
}
