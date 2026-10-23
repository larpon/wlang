// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import strings
import w
import w.ast
import w.types
import w.facts as _ { ScopeKey }

fn (mut g Gen) gen_expr(id ast.ExprId) string {
	if id == ast.c_nothing {
		return '0'
	}
	e := g.a.expr(id)
	return match e {
		ast.BasicLitExpr {
			g.gen_basic_lit(e)
		}
		ast.NilExpr {
			'((void*)0)'
		}
		ast.IdentExpr {
			g.gen_ident(e)
		}
		ast.ContextExpr {
			'(*${c_ctx_var})'
		}
		ast.GroupExpr {
			'(${g.gen_expr(e.expr)})'
		}
		ast.InfixExpr {
			g.gen_infix(e)
		}
		ast.PrefixExpr {
			g.gen_prefix(e)
		}
		ast.AssignExpr {
			g.gen_assign_expr(e)
		}
		ast.CastExpr {
			g.gen_cast(e)
		}
		ast.CallExpr {
			g.gen_call(e)
		}
		ast.MemberExpr {
			g.gen_member(e)
		}
		ast.IndexExpr {
			g.gen_index(e)
		}
		ast.UnionOrStructInitExpr {
			g.gen_struct_init(e)
		}
		ast.IfExpr {
			g.gen_if_expr(e)
		}
		ast.ArrayInitExpr {
			g.gen_fixed_array_init(e)
		}
		ast.FnExpr {
			g.unique_fn_c_name(e.scope_id())
		}
		ast.CompTimeExpr {
			g.gen_comptime_expr(e)
		}
		else {
			'/* TODO expr: ${e.type_name()} */ 0'
		}
	}
}

// gen_cast emits a cast.
fn (mut g Gen) gen_cast(e ast.CastExpr) string {
	ct := g.c_type(e.type)
	inner := g.a.expr(e.expr)
	if inner is ast.IdentExpr && g.unalias_type(g.resolve_type(e.type)).is_ref() {
		if key := g.resolve_fn_key(inner.value, inner.scope_id) {
			if inner.value !in g.local_types {
				return g.c_callback(key, ct)
			}
		}
	}
	return '(${ct})(${g.gen_expr(e.expr)})'
}

// gen_assign_expr emits an assignment.
fn (mut g Gen) gen_assign_expr(e ast.AssignExpr) string {
	left := g.a.expr(e.left)
	if left is ast.IdentExpr && left.value == w.c_ignore_ident {
		// `_ := <right expr>`
		return '((void)(${g.gen_expr(e.right)}))'
	}
	if g.is_from_context(e.left) {
		g.owns_ctx = true
	}
	return '(${g.gen_expr(e.left)} ${e.operator.lexeme} ${g.gen_expr(e.right)})'
}

// gen_comptime_expr emits a C form of a compile-time expression.
// HACK: TODO We leave a unresolved `$sizeof` expression for `cgen` to emit as `sizeof(<C type>)`... :( *urgh*
// See also: Cat.make_type_size_expr
fn (mut g Gen) gen_comptime_expr(e ast.CompTimeExpr) string {
	if e.ident == .sizeof && e.poly_args.len == 1 {
		return 'sizeof(${g.c_type(e.poly_args[0])})'
	}
	panic('(${@FILE_LINE}) unexpected compile time expression "${e.ident}"')
}

fn (mut g Gen) gen_basic_lit(e ast.BasicLitExpr) string {
	return match e.kind {
		.integer {
			c_integer_literal(e.value)
		}
		.float {
			v := e.value.replace('_', '')
			if v.contains('.') || v.contains('e') || v.contains('E') {
				v
			} else {
				v + '.0'
			}
		}
		.bool {
			e.value
		}
		.rune {
			lit, _ := c_char_literal(e.value)
			lit
		}
		.string {
			g.gen_string_value(e.value)
		}
		.cstring {
			lit, _ := c_string_literal(e.value)
			'(char*)${lit}'
		}
	}
}

fn (mut g Gen) gen_string_value(value string) string {
	lit, n := c_string_literal(value)
	return '((${c_ty_string}){ .str = (${c_ty_u8}*)${lit}, .len = ${n} })'
}

fn (mut g Gen) gen_ident(e ast.IdentExpr) string {
	if e.value == 'nil' {
		return '((void*)0)'
	}
	if fv := g.foreign_vars[e.value] {
		if fv.symbol != '' {
			if fv.lib != '' {
				g.used_foreign_libs[fv.lib] = true
			}
			if fv.is_getter {
				return '(*${fv.symbol}())'
			}
			return fv.symbol
		}
	}
	if key := g.resolve_fn_key(e.value, e.scope_id) {
		if e.value !in g.local_types {
			return g.unique_fn_c_name(key)
		}
	}
	if g.ref_params[e.value] {
		// `array`/`map` as references like in the VM
		return '(*${mangle(c_prefix_var, e.value)})'
	}
	if name := g.global_c_name(e.value, e.scope_id) {
		return name
	}
	return mangle(c_prefix_var, e.value)
}

// str_cmp_c returns the C code comparing the `string`s `left` and `right` with `op`, or `none`.
// NOTE: kept out of `gen_infix` so its stack frame stays small for long infix chains
fn str_cmp_c(op string, left string, right string) ?string {
	return match op {
		'==' { 'w_str_eq(${left}, ${right})' }
		'!=' { '(!w_str_eq(${left}, ${right}))' }
		'<', '<=', '>', '>=' { '(w_str_cmp(${left}, ${right}) ${op} 0)' }
		else { none }
	}
}

fn (mut g Gen) gen_infix(e ast.InfixExpr) string {
	if e.operator.lexeme in ['&&', '||']! {
		return g.gen_logical_operand(g.gen_expr(e.left), e)
	}
	op := c_binop(e.operator.lexeme)
	left := g.gen_expr(e.left)
	right := g.gen_expr(e.right)
	// NOTE: string comparison cannot use C `==`/`!=` on the struct...
	lt := g.infer(e.left)
	rt := g.infer(e.right)
	l_str := !lt.is_ref()
		&& (lt.unwrap_alias() is types.String || lt.unwrap_alias().is_builtin_string())
	r_str := !rt.is_ref() && rt.unwrap_alias() is types.String
	if l_str {
		if cmp := str_cmp_c(op, left, right) {
			return cmp
		}
	}
	// TODO: fix string concatenation (so `+` is not needed).

	// NOTE: convert != string operands via `str()` method:
	if op == '+' && (l_str || r_str) {
		return 'w_str_cat(${g.stringify(e.left)}, ${g.stringify(e.right)})'
	}

	if op in ['+', '-']! && lt.is_ref() && !rt.is_ref() {
		ltype := g.c_type(lt)
		return '((${ltype})((${c_ty_u8}*)(${left}) ${op} (${right})))'
	}
	if e.operator.lexeme == '>>>' {
		shifted := '((${g.unsigned_c_type(lt)})(${left}) >> (${right}))'
		if narrow := g.narrow_int_c_type(op, lt, rt) {
			return '((${narrow})${shifted})'
		}
		return shifted
	}
	if s := g.mixed_int_cmp(op, left, right, lt, rt) {
		return s
	}
	if narrow := g.narrow_int_c_type(op, lt, rt) {
		return '((${narrow})(${left} ${op} ${right}))'
	}
	return '(${left} ${op} ${right})'
}

// gen_logical_operand returns `left && right` / `left || right` of `e`.
fn (mut g Gen) gen_logical_operand(left string, e ast.InfixExpr) string {
	op := c_binop(e.operator.lexeme)
	mut pb := strings.new_builder(128)
	g.flush_pending(mut pb)
	right := g.gen_expr(e.right)
	if g.pending.len == 0 {
		g.pending.write_string(pb.str())
		return '(${left} ${op} ${right})'
	}
	tmp := g.new_tmp()
	g.line(mut pb, '${c_ty_bool} ${tmp} = ${left};')
	cond := if e.operator.lexeme == '&&' { tmp } else { '!${tmp}' }
	g.line(mut pb, 'if (${cond}) {')
	g.flush_pending(mut pb)
	g.indent++
	g.line(mut pb, '${tmp} = ${right};')
	g.indent--
	g.line(mut pb, '}')
	g.pending.write_string(pb.str())
	return tmp
}

fn (mut g Gen) narrow_int_c_type(op string, lt types.Type, rt types.Type) ?string {
	if op !in c_width_ops || lt.is_ref() || rt.is_ref() {
		return none
	}
	lb := g.resolve_type(lt).unwrap_alias().with_refs(0)
	rb := g.resolve_type(rt).unwrap_alias().with_refs(0)
	base := types.combine_arithmetic_types(lb, rb)
	if base is types.Primitive && base.type in c_narrow_primitives {
		return g.c_type(base)
	}
	return none
}

fn (mut g Gen) mixed_int_cmp(op string, left string, right string, lt types.Type, rt types.Type) ?string {
	if op !in ['<', '<=', '>', '>=', '==', '!=']! || lt.is_ref() || rt.is_ref() {
		return none
	}
	lb := g.resolve_type(lt).unwrap_alias().with_refs(0)
	rb := g.resolve_type(rt).unwrap_alias().with_refs(0)
	if lb is types.Primitive && rb is types.Primitive {
		if lb.type.is_signed_integer() && rb.type.is_unsigned_integer() {
			return '${mixed_cmp_helper(op)}((${c_ty_i64})(${left}), (${c_ty_u64})(${right}))'
		}
		if lb.type.is_unsigned_integer() && rb.type.is_signed_integer() {
			// Swap operands (and the operator) to the (signed, unsigned) helper form.
			return '${mixed_cmp_helper(swap_cmp_op(op))}((${c_ty_i64})(${right}), (${c_ty_u64})(${left}))'
		}
	}
	return none
}

fn mixed_cmp_helper(op string) string {
	return match op {
		'<' { 'w_cmp_lt_iu' }
		'<=' { 'w_cmp_le_iu' }
		'>' { 'w_cmp_gt_iu' }
		'>=' { 'w_cmp_ge_iu' }
		'==' { 'w_cmp_eq_iu' }
		'!=' { 'w_cmp_ne_iu' }
		else { panic('(${@FILE_LINE}) no mixed comparison helper for operator "${op}"') }
	}
}

fn swap_cmp_op(op string) string {
	return match op {
		'<' { '>' }
		'<=' { '>=' }
		'>' { '<' }
		'>=' { '<=' }
		'==' { '==' }
		'!=' { '!=' }
		else { panic('(${@FILE_LINE}) no swapped operator for "${op}"') }
	}
}

fn (mut g Gen) unsigned_c_type(t types.Type) string {
	base := g.resolve_type(t).unwrap_alias().with_refs(0)
	if base is types.Primitive {
		return match base.type {
			.i8, .u8 { c_ty_u8 }
			.i16, .u16 { c_ty_u16 }
			.i64, .u64 { c_ty_u64 }
			.isize, .usize { c_ty_usize }
			else { c_ty_u32 }
		}
	}
	return c_ty_u32
}

fn (mut g Gen) str_method_key(id ast.ExprId) ?string {
	raw := g.infer(id)
	t := raw.unwrap_alias()
	if !t.is_ref() && t is types.String {
		return none
	}
	if key := g.method_key_for(raw, w.c_str_method) {
		return key
	}
	return g.method_key_for(t, w.c_str_method)
}

// stringify returns C producing a `w_string` for `id` (identity for strings, else its `str()` method).
fn (mut g Gen) stringify(id ast.ExprId) string {
	if key := g.str_method_key(id) {
		if fe := g.find_fn(key) {
			recv := g.coerce_arg(id, g.effective_param_type(fe, 0))
			return '${g.unique_fn_c_name(key)}(${c_ctx_var}, ${recv}, ${c_ctx_var}->${c_field(w.c_allocator_field)})'
		}
	}
	return g.gen_expr(id)
}

fn (g &Gen) amp_depth(e ast.PrefixExpr) (int, ast.ExprId) {
	mut depth := 1
	mut cur_id := e.right
	for {
		ce := g.a.expr(cur_id)
		if ce is ast.PrefixExpr && ce.operator.lexeme == '&' {
			depth += 1
			cur_id = ce.right
			continue
		}
		break
	}
	return depth, cur_id
}

// is_from_context returns `true` if `id` belongs to `context`.
fn (g &Gen) is_from_context(id ast.ExprId) bool {
	e := g.a.expr(id)
	return match e {
		ast.ContextExpr { true }
		ast.MemberExpr { g.is_from_context(e.left) }
		ast.IndexExpr { g.is_from_context(e.left) }
		ast.GroupExpr { g.is_from_context(e.expr) }
		else { false }
	}
}

fn (mut g Gen) gen_prefix(e ast.PrefixExpr) string {
	op := match e.operator.lexeme {
		'not' { '!' }
		else { e.operator.lexeme }
	}
	right := g.a.expr(e.right)
	if e.operator.lexeme == '&' && g.is_from_context(e.right) {
		g.owns_ctx = true
	}
	// `&&ident`, `&&&&ident`, ... N derefs (even depth 2N)
	if e.operator.lexeme == '&' {
		depth, inner_id := g.amp_depth(e)
		if depth % 2 == 0 && g.a.expr(inner_id) is ast.IdentExpr {
			return '(${'*'.repeat(depth / 2)}${g.gen_expr(inner_id)})'
		}
	}
	if e.operator.lexeme == '&' && right is ast.UnionOrStructInitExpr {
		// heap allocated struct `&T{...}` allocate via `context` or a user supplied `@allocator:`
		t := g.infer(e.right)
		ct := g.c_type(t)
		tmp := g.new_tmp()
		alloc := g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_allocator_ident}.alloc')
		alloc_arg := if kv := right.at_allocator_field(g.a) {
			g.gen_expr(kv.value)
		} else {
			'${c_ctx_var}->${c_field(w.c_allocator_field)}'
		}
		// an enum has no fields to init so use first declared field
		mut init_value := ''
		enum_t := t.unwrap_alias()
		if enum_t is types.Enum {
			decl := g.enum_decl_in(enum_t.ident, enum_t.scope_id) or {
				panic('(${@FILE_LINE}) no declaration of enum "${enum_t.ident}" in "${enum_t.scope_id}"')
			}
			if decl.fields.len == 0 {
				panic('(${@FILE_LINE}) enum "${decl.ident}" has no fields to allocate with `&`')
			}
			init_value = '${g.enum_c_name(decl.ident, decl.scope_id)}_${decl.fields[0].ident}'
		} else {
			init_value = g.gen_expr(e.right)
		}
		return '({ ${ct}* ${tmp} = (${ct}*)${alloc}(${c_ctx_var}, ${alloc_arg}, sizeof(${ct})); *${tmp} = ${init_value}; ${tmp}; })'
	}
	return '(${op}${g.gen_expr(e.right)})'
}

fn (mut g Gen) gen_member(e ast.MemberExpr) string {
	left := g.a.expr(e.left)
	// `EnumType.field` (incl. alias to enum)
	if left is ast.IdentExpr {
		if enum_name := g.enum_c_type_name(left.value, left.scope_id) {
			return '${enum_name}_${e.ident}'
		}
	}
	// `module.Enum.field` (e.g. `mem.AllocatorMode.alloc`)
	if name := g.module_enum_field(e) {
		return name
	}
	// `module.const` (e.g. `math.pi`) and `module.fn` as a value (e.g. `term.gray`)
	if left is ast.IdentExpr {
		if name := g.module_member(left, e.ident) {
			return name
		}
		if module_ast := g.facts.module_ast_of(left.value, ScopeKey.from_id(left.scope_id)) {
			key := '${module_ast.scope_id}.${e.ident}'
			if g.fn_keys[key] {
				return g.unique_fn_c_name(key)
			}
		}
	}
	left_t := g.infer(e.left)
	base := left_t.unwrap_alias().with_refs(0)
	// `.len` on a fixed array is known at compile time
	if e.ident == 'len' && base is types.FixedArray {
		n := if base.len < 0 { 0 } else { base.len }
		return '${n}'
	}
	// A method used as a value (e.g. `x := recv.method`)
	is_field := (base is types.Struct && base.has_field(e.ident))
		|| (base is types.Union && base.has_field(e.ident))
	if !is_field {
		if key := g.method_key_for(left_t, e.ident) {
			return g.unique_fn_c_name(key)
		}
		if key := g.method_key_for(left_t.unwrap_alias(), e.ident) {
			return g.unique_fn_c_name(key)
		}
	}
	arrow := if g.unalias_type(left_t).is_ref() { '->' } else { '.' }
	return '(${g.gen_expr(e.left)})${arrow}${c_field(e.ident)}'
}

fn (g &Gen) module_member(mod_ident ast.IdentExpr, ident string) ?string {
	module_ast := g.facts.module_ast_of(mod_ident.value, ScopeKey.from_id(mod_ident.scope_id))?
	key := ScopeKey.from_id(module_ast.scope_id)
	obj, _ := g.facts.find_object(ident, key)
	if obj == none {
		return none
	}
	for sid in module_ast.body {
		stmt := module_ast.stmt(sid)
		if stmt is ast.DeclStmt && stmt.ident == ident {
			if module_ast.expr(stmt.value) is ast.FnExpr {
				return none
			}
			return g.global_c_names['${stmt.scope_id}.${ident}'] or { return none }
		}
	}
	return none
}

fn (mut g Gen) module_enum_field(e ast.MemberExpr) ?string {
	leftmost := g.a.left_most(e.left)
	left := g.a.expr(e.left)
	if leftmost is ast.IdentExpr && left is ast.MemberExpr {
		module_ast := g.facts.module_ast_of(leftmost.value, ScopeKey.from_id(leftmost.scope_id))?
		key := ScopeKey.from_id(module_ast.scope_id)
		enum_type_name := left.ident
		type_opt, _ := g.facts.find_type(enum_type_name, key)
		if type_obj := type_opt {
			resolved := g.facts.resolve_type(type_obj, key, alias: true)
			if resolved is types.Enum && resolved.has_field(e.ident) {
				return '${g.enum_c_name(resolved.ident, resolved.scope_id)}_${e.ident}'
			}
		}
	}
	return none
}

// enum_c_type_name returns the C enum type name for `ident`, as seen from `scope_id`.
fn (mut g Gen) enum_c_type_name(ident string, scope_id string) ?string {
	cache_key := 'ref:${scope_id}|${ident}'
	if cached := g.enum_c_names[cache_key] {
		if cached == '' {
			return none
		}
		return cached
	}
	mut name := ''
	key := ScopeKey.from_id(scope_id)
	type_opt, _ := g.facts.find_type(ident, key)
	if t := type_opt {
		resolved := g.facts.resolve_type(t, key, alias: true)
		if resolved is types.Enum {
			name = g.enum_c_name(resolved.ident, resolved.scope_id)
		}
	}
	g.enum_c_names[cache_key] = name
	if name == '' {
		return none
	}
	return name
}

fn (mut g Gen) gen_index(e ast.IndexExpr) string {
	left_t := g.infer(e.left)
	base := left_t.unwrap_alias().with_refs(0)
	left := g.gen_expr(e.left)
	idx := g.gen_expr(e.index)
	// `&void`
	if left_t.unwrap_alias().is_voidptr() {
		return '((${c_ty_u8}*)(${left}))[${idx}]'
	}

	if base is types.Array {
		et := g.c_ptr_type(base.value_type)
		arr := if g.unalias_type(left_t).is_ref() { '*(${left})' } else { left }
		return '(*(${et})w_array_at(${arr}, ${idx}))'
	}

	if base is types.FixedArray {
		// TODO: fixed array *member of a `@[foreign]` struct* is a C array in the real C type??
		left_expr := g.a.expr(e.left)
		if left_expr is ast.MemberExpr {
			owner := g.infer(left_expr.left).unwrap_alias().with_refs(0)
			if owner is types.Struct {
				if owner.is_foreign || g.foreign_types[owner.ident] {
					return '(${left})[${idx}]'
				}
			}
		}
		arrow := if g.unalias_type(left_t).is_ref() { '->' } else { '.' }
		return '(${left})${arrow}data[${idx}]'
	}

	if base is types.String {
		arrow := if g.unalias_type(left_t).is_ref() { '->' } else { '.' }
		return '(${left})${arrow}str[${idx}]'
	}
	return '(${left})[${idx}]'
}

fn (g &Gen) fixed_array_type(e ast.ArrayInitExpr) types.FixedArray {
	if e.type is types.FixedArray {
		return e.type as types.FixedArray
	}
	mut n := e.exprs.len
	if e.len != ast.c_nothing {
		le := g.a.expr(e.len)
		if le is ast.BasicLitExpr && le.kind == .integer {
			n = le.value.replace('_', '').int()
		}
	}
	return types.FixedArray{
		value_type: e.type
		len:        n
	}
}

fn (mut g Gen) gen_fixed_array_init(e ast.ArrayInitExpr) string {
	fa := g.fixed_array_type(e)
	name := g.fixed_array_name(fa)
	n := if fa.len < 0 { 0 } else { fa.len }
	fill := if e.init != ast.c_nothing {
		g.gen_expr(e.init)
	} else {
		g.gen_type_default(fa.value_type)
	}
	mut elems := []string{cap: n}
	for i in 0 .. n {
		if i < e.exprs.len {
			elems << g.gen_expr(e.exprs[i])
		} else {
			elems << fill
		}
	}
	if elems.len == 0 {
		return '((${name}){0})'
	}
	return '((${name}){ .data = { ${elems.join(', ')} } })'
}

fn (mut g Gen) gen_type_default(t_in types.Type) string {
	t := g.resolve_type(t_in)
	if t.is_ref() {
		return '((void*)0)'
	}
	base := t.unwrap_alias()
	match base {
		types.Primitive {
			if base.type in [.f32, .f64, .untyped_float]! {
				return '0.0'
			}
			if base.type in [.bool, .untyped_bool]! {
				return 'false'
			}
			return '0'
		}
		types.String {
			return '((w_string){0})'
		}
		types.Struct, types.Union {
			if ai, decl := g.find_struct_or_union_type(base.ident, base) {
				saved := g.a
				unsafe {
					g.a = g.all_asts[ai]
				}
				mut parts := []string{}
				for f in decl.fields {
					v := if f.default != ast.c_nothing {
						g.gen_expr(f.default)
					} else {
						g.gen_type_default(f.type)
					}
					parts << '.${c_field(f.ident)} = ${v}'
				}
				unsafe {
					g.a = saved
				}
				if parts.len == 0 {
					return '((${g.clash_safe_c_name(base.ident, base)}){0})'
				}
				return '((${g.clash_safe_c_name(base.ident, base)}){ ${parts.join(', ')} })'
			}
			return '((${g.clash_safe_c_name(base.ident, base)}){0})'
		}
		else {
			return '((${g.c_type(base)}){0})'
		}
	}
}

fn (g &Gen) find_struct_or_union_type(ident string, t types.Type) ?(int, ast.UnionOrStructDeclStmt) {
	name_clashes := g.clashing_type_names[ident]
	resolved := g.resolve_type(t).with_refs(0)
	want_scope := match resolved {
		types.Struct { resolved.scope_id }
		types.Union { resolved.scope_id }
		else { '' }
	}
	for i, ai in g.all_asts {
		for sid in ai.body {
			stmt := ai.stmt(sid)
			if stmt is ast.UnionOrStructDeclStmt && stmt.ident == ident {
				if name_clashes && stmt.scope_id != want_scope {
					continue
				}
				return i, stmt
			}
		}
	}
	return none
}

fn (mut g Gen) init_c_name(e ast.UnionOrStructInitExpr) string {
	if g.clashing_type_names[e.type_ident] {
		scope_id := if e.origin_scope_id != '' { e.origin_scope_id } else { g.cur_scope }
		type_opt, _ := g.facts.find_type(e.type_ident, ScopeKey.from_id(scope_id))
		if t := type_opt {
			return g.clash_safe_c_name(e.type_ident, t)
		}
	}
	return g.type_c_name(e.type_ident)
}

fn (mut g Gen) gen_struct_init(e ast.UnionOrStructInitExpr) string {
	if prim := w.typed_primitive_from(e.type_ident) {
		if e.fields.len == 0 {
			return '((${g.c_type(types.Type(types.primitive(prim)))})0)'
		}
	}
	ct := g.init_c_name(e)
	mut parts := []string{}
	for kv in e.fields {
		key := g.a.expr(kv.key)
		fname := if key is ast.IdentExpr { key.value } else { '' }
		if fname.starts_with('@') && e.type_ident != w.c_builtin_context_ident {
			// `@` keys (e.g. the `@allocator:` in a heap init) are semi-magic fields but a real one on `context`
			continue
		}
		parts << '.${c_field(fname)} = ${g.gen_expr(kv.value)}'
	}
	if parts.len == 0 {
		return '((${ct}){0})'
	}
	return '((${ct}){ ${parts.join(', ')} })'
}

fn (mut g Gen) gen_if_expr(e ast.IfExpr) string {
	// Ternary form for simple `if cond { a } else { b }` expressions
	if !e.is_match() && e.unwrap_ident == '' && e.elseif.len == 0 && e.else != ast.c_nothing {
		if a := g.single_block_expr(e.body) {
			if b := g.single_block_expr(e.else) {
				if !g.is_call_to_no_return(a) && !g.is_call_to_no_return(b)
					&& !g.expr_has_or_unwrap(a) && !g.expr_has_or_unwrap(b) {
					return '((${g.gen_expr(e.cond)}) ? (${g.gen_expr(a)}) : (${g.gen_expr(b)}))'
				}
			}
		}
	}
	// .. or statement expression
	t := g.infer_if_result(e)
	tmp := g.new_tmp()
	mut sb := strings.new_builder(256)
	saved := g.indent
	g.indent = 0
	sb.write_string('({ ${g.c_type(t)} ${tmp};')
	mut tb := strings.new_builder(256)
	g.gen_if(mut tb, e, tmp)
	sb.write_string(' ' + tb.str().replace('\n', ' '))
	sb.write_string(' ${tmp}; })')
	g.indent = saved
	return sb.str()
}

// expr_has_or_unwrap returns `true` if `id`'s subtree unwraps a result/option.
fn (g &Gen) expr_has_or_unwrap(id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	e := g.a.expr(id)
	match e {
		ast.CallExpr {
			if e.propagate || e.or_block != ast.c_nothing {
				return true
			}
			for arg in e.args {
				if g.expr_has_or_unwrap(arg) {
					return true
				}
			}
			return g.expr_has_or_unwrap(e.callee)
		}
		ast.IndexExpr {
			if e.or_block != ast.c_nothing {
				return true
			}
			return g.expr_has_or_unwrap(e.left) || g.expr_has_or_unwrap(e.index)
		}
		ast.InfixExpr {
			return g.expr_has_or_unwrap(e.left) || g.expr_has_or_unwrap(e.right)
		}
		ast.AssignExpr {
			return g.expr_has_or_unwrap(e.left) || g.expr_has_or_unwrap(e.right)
		}
		ast.PrefixExpr {
			return g.expr_has_or_unwrap(e.right)
		}
		ast.GroupExpr {
			return g.expr_has_or_unwrap(e.expr)
		}
		ast.CastExpr {
			return g.expr_has_or_unwrap(e.expr)
		}
		ast.MemberExpr {
			return g.expr_has_or_unwrap(e.left)
		}
		ast.StringInterLitExpr {
			for x in e.expr_ids {
				if g.expr_has_or_unwrap(x) {
					return true
				}
			}
			return false
		}
		else {
			return false
		}
	}
}

fn (g &Gen) single_block_expr(body_id ast.StmtId) ?ast.ExprId {
	body := g.a.stmt(body_id)
	if body is ast.BlockStmt {
		if body.body.len == 1 {
			st := g.a.stmt(body.body[0])
			if st is ast.ExprStmt {
				return st.expr
			}
		}
	}
	return none
}

fn (g &Gen) last_block_expr(body_id ast.StmtId) ?ast.ExprId {
	body := g.a.stmt(body_id)
	if body is ast.BlockStmt {
		if body.body.len > 0 {
			st := g.a.stmt(body.body.last())
			if st is ast.ExprStmt {
				return st.expr
			}
		}
	}
	return none
}

fn (mut g Gen) infer_if_result(e ast.IfExpr) types.Type {
	if t := g.branch_result_type(e.body) {
		return t
	}
	for elif in e.elseif {
		if t := g.branch_result_type(elif.body) {
			return t
		}
	}
	if t := g.branch_result_type(e.else) {
		return t
	}
	return types.c_type_unknown
}

// branch_result_type returns the type of the branch block's *last* expression, if it has one.
fn (mut g Gen) branch_result_type(body_id ast.StmtId) ?types.Type {
	if body_id == ast.c_nothing {
		return none
	}
	ex := g.last_block_expr(body_id)?
	t := g.infer(ex)
	if t.is_nil() {
		return types.c_type_void.with_refs(1)
	}
	return t
}

fn (mut g Gen) gen_call(e ast.CallExpr) string {
	if e.is_spawn {
		return g.gen_spawn(e)
	}
	if e.propagate || e.or_block != ast.c_nothing {
		if crt := g.call_return_type(e) {
			if is_opt_res(crt) {
				return g.unwrap_call_into_temp(e, crt)
			}
		}
	}
	raw := g.gen_call_raw(e)
	if !e.propagate && e.or_block == ast.c_nothing {
		if crt := g.call_return_type(e) {
			if is_opt_res(crt) {
				return '(${raw}).${c_res_val}'
			}
		}
	}
	return raw
}

fn (mut g Gen) gen_call_raw(e ast.CallExpr) string {
	callee := g.a.expr(e.callee)
	// Named function or method?
	if callee is ast.IdentExpr {
		if key := g.resolve_fn_key(callee.value, callee.scope_id) {
			return g.emit_resolved_call(key, e.args)
		}
	} else if callee is ast.MemberExpr {
		if key := g.member_call_key(e.callee, callee) {
			return g.emit_resolved_call(key, e.args)
		}
		g.check_member_call_field(callee)
	}

	// *all* W functions take `context` as first param...
	mut args := [c_ctx_var]
	callee_type := g.resolve_type(g.infer(e.callee)).unwrap_alias()
	if callee_type is types.FnType {
		for i, arg in e.args {
			if i < callee_type.params.len && !callee_type.params[i].is_variadic {
				args << g.coerce_arg(arg, g.promote_ref_param_type(callee_type.params[i].type))
			} else {
				args << g.gen_expr(arg)
			}
		}
	} else {
		for arg in e.args {
			args << g.gen_expr(arg)
		}
	}
	return '${g.gen_expr(e.callee)}(${args.join(', ')})'
}

fn (mut g Gen) check_member_call_field(e ast.MemberExpr) {
	recv := g.resolve_type(g.infer(e.left)).unwrap_alias().with_refs(0)
	match recv {
		types.Struct {
			if recv.has_field(e.ident) {
				return
			}
		}
		types.Union {
			if recv.has_field(e.ident) {
				return
			}
		}
		else {}
	}
	panic('(${@FILE_LINE}) no method "${e.ident}" (or field) declared for "${recv.ident()}", in scope "${g.a.scope_id}" at ${e.pos}')
}

fn (mut g Gen) emit_resolved_call(key string, arg_ids []ast.ExprId) string {
	fe := g.find_fn(key) or { return '0 /* unresolved fn ${key} */' }
	mut name := g.unique_fn_c_name(key)
	mut cast := ''
	mut from_header := false
	if foreign := fe.foreign.get() {
		g.used_foreign_libs[foreign.lib] = true
		name = if foreign.symbol != '' { foreign.symbol } else { fe.ident }
		if g.foreign_lib_has_include(foreign.lib) {
			from_header = true
			if rt := fe.return_type.get() {
				ct := g.c_type(rt)
				if ct != c_ty_void {
					cast = '(${ct})'
				}
			}
		}
	}
	mut args := []string{}
	if !fe.foreign.present {
		args << c_ctx_var // implicit `context` except `$foreign`
	}
	for i, arg in arg_ids {
		if i < fe.params.len {
			ptype := g.effective_param_type(fe, i)
			s := g.coerce_arg(arg, ptype)
			args << if from_header && g.resolve_type(ptype).is_ref() {
				'(${c_ty_void}*)${s}'
			} else {
				s
			}
		} else {
			args << g.gen_expr(arg)
		}
	}
	return '${cast}${name}(${args.join(', ')})'
}

fn (mut g Gen) coerce_arg(arg ast.ExprId, ptype types.Type) string {
	pt := g.resolve_type(ptype)
	at := g.infer(arg)
	// A fixed-array argument, passed to a dynamic array parameter (is currently a variadic call) is passed as a "view".
	if pt is types.Array && at is types.FixedArray {
		elem_c := g.c_type(pt.value_type)
		n := at.len
		amp := if pt.refs > 0 { '&' } else { '' }
		if n <= 0 {
			// Empty var arg = an empty view. (Do not emit a zero length C fixed array (`int x[0]`))
			return '(${amp}(${c_ty_array}){ .data = (void*)0, .len = 0, .cap = 0, .elem_size = sizeof(${elem_c}) })'
		}
		s := g.gen_expr(arg)
		return '(${amp}(${c_ty_array}){ .data = (void*)(${s}).data, .len = ${n}, .cap = ${n}, .elem_size = sizeof(${elem_c}) })'
	}
	s := g.gen_expr(arg)
	// NOTE: an alias like `alias PtRef = &Pt` is a reference
	pt_is_ref := g.unalias_type(pt).is_ref()
	at_is_ref := g.unalias_type(at).is_ref()
	if pt_is_ref && !at_is_ref && !at.is_nil() {
		if !g.is_addressable_arg(arg) {
			return '((${g.c_type(at)}[1]){ ${s} })'
		}
		if g.is_from_context(arg) {
			g.owns_ctx = true
		}
		return '(&(${s}))'
	}
	if !pt_is_ref && at_is_ref {
		return '(*(${s}))'
	}
	return s
}

// is_addressable_arg returns `true` if (C expression of) `arg` can be referenced (have its address taken)
fn (mut g Gen) is_addressable_arg(arg ast.ExprId) bool {
	e := g.a.expr(arg)
	return match e {
		ast.IdentExpr {
			true
		}
		ast.GroupExpr {
			g.is_addressable_arg(e.expr)
		}
		ast.PrefixExpr {
			e.operator.kind == .star
		}
		ast.MemberExpr {
			g.is_addressable_arg(e.left) || g.infer(e.left).is_ref()
		}
		ast.IndexExpr {
			left_t := g.infer(e.left)

			g.is_addressable_arg(e.left) || left_t.is_ref()
				|| g.resolve_type(left_t).unwrap_alias() is types.Array
		}
		else {
			false
		}
	}
}

fn (g &Gen) foreign_symbol(ident string, scope_id string) ?string {
	key := g.resolve_fn_key(ident, scope_id) or { return none }
	fe := g.find_fn(key) or { return none }
	foreign := fe.foreign.get() or { return none }
	return if foreign.symbol != '' { foreign.symbol } else { fe.ident }
}

fn (mut g Gen) member_call_key(id ast.ExprId, e ast.MemberExpr) ?string {
	if access := g.facts.access_table.access_of(g.a.scope_id, id) {
		if access.method_scope_id != '' && g.fn_keys[access.method_scope_id] {
			return access.method_scope_id
		}
	}
	// Method on a typed receiver.
	left_t := g.infer(e.left)
	if key := g.method_key_for(left_t, e.ident) {
		return key
	}
	if key := g.method_key_for(left_t.unwrap_alias(), e.ident) {
		return key
	}
	// Module level function: `mod.fn(...)`.
	left := g.a.expr(e.left)
	if left is ast.IdentExpr {
		if module_ast := g.facts.module_ast_of(left.value, ScopeKey.from_id(left.scope_id)) {
			mod_cand := '${module_ast.scope_id}.${e.ident}'
			if g.fn_keys[mod_cand] {
				return mod_cand
			}
		}
	}
	return none
}

fn (mut g Gen) method_key_for(t types.Type, method string) ?string {
	type_scope, type_ident := g.type_scope_ident(t) or { return none }
	scoped := '${type_scope}.${type_ident}.${method}'
	if g.fn_keys[scoped] {
		return scoped
	}
	if key := g.method_key(type_ident, method) {
		return key
	}
	// `alias A = T` inherits `T`s methods
	target := g.resolve_type(g.resolve_type(t).unwrap_alias())
	if target.ident() != t.ident() {
		if _, target_ident := g.type_scope_ident(target) {
			if key := g.method_key(target_ident, method) {
				return key
			}
		}
	}
	base := t.with_refs(0)
	if base is types.Array {
		return g.method_key(w.c_builtin_array_ident, method)
	}
	if base is types.Map {
		return g.method_key(w.c_builtin_map_ident, method)
	}
	return none
}

fn (g &Gen) method_key(type_ident string, method string) ?string {
	exact := '${w.c_global_ident}.${type_ident}.${method}'
	if g.fn_keys[exact] {
		return exact
	}
	if !g.suffix_ready {
		panic('(${@FILE_LINE}) method_key called before `fn_keys` is complete')
	}
	return g.suffix_keys['.${type_ident}.${method}'] or { return none }
}

fn (mut g Gen) index_suffix_keys() {
	for k, _ in g.fn_keys {
		for i := 0; i < k.len; i++ {
			if k[i] == `.` {
				suffix := k[i..]
				if suffix !in g.suffix_keys {
					g.suffix_keys[suffix] = k
				}
			}
		}
	}
	g.suffix_ready = true
}

fn (g &Gen) type_scope_ident(t types.Type) ?(string, string) {
	base := t.with_refs(0)
	if t.is_ref() && (base is types.Primitive || base is types.Void) {
		return w.c_global_ident, t.method_receiver_ident()
	}
	match base {
		types.Primitive { return w.c_global_ident, base.ident() }
		types.String { return w.c_global_ident, w.c_builtin_string_ident }
		types.Array { return w.c_global_ident, base.ident() }
		types.Map { return w.c_global_ident, base.ident() }
		types.Rune { return w.c_global_ident, w.c_builtin_rune_ident }
		types.Struct { return base.scope_id, base.ident }
		types.Union { return base.scope_id, base.ident }
		types.Enum { return base.scope_id, base.ident }
		types.FixedArray { return w.c_global_ident, base.ident() }
		types.Alias { return g.find_type_scope(base.ident), base.ident }
		else { return none }
	}
}

fn (g &Gen) find_type_scope(ident string) string {
	if scope_id := g.type_scopes[ident] {
		return scope_id
	}
	return w.c_global_ident
}

fn (g &Gen) find_fn(key string) ?ast.FnExpr {
	if fd := g.fn_defs[key] {
		return fd.fe
	}
	return none
}

fn (mut g Gen) gen_print(mut b strings.Builder, s ast.PrintStmt) {
	stream := if s.kind in [.eprint, .eprintln]! { 'stderr' } else { 'stdout' }
	newline := s.kind in [.println, .eprintln]!
	t := g.infer(s.expr).unwrap_alias()
	val := g.gen_expr(s.expr)
	nl := if newline { 'fputc(\'\\n\', ${stream});' } else { '' }
	base := t.with_refs(0)
	if !t.is_ref() && base is types.String {
		tmp := g.new_tmp()
		g.line(mut b, '{ w_string ${tmp} = ${val}; fwrite(${tmp}.str, 1, ${tmp}.len, ${stream}); ${nl} }')
		return
	}
	if t.is_ref() {
		g.line(mut b, 'fprintf(${stream}, "%p", (void*)(${val})); ${nl}')
		return
	}
	if base is types.Primitive {
		fmt := print_fmt(base.type)
		cast := print_cast(base.type)
		if base.type in [.bool, .untyped_bool]! {
			g.line(mut b, 'fprintf(${stream}, "%s", (${val}) ? "true" : "false"); ${nl}')
			return
		}
		g.line(mut b, 'fprintf(${stream}, "${fmt}", ${cast}(${val})); ${nl}')
		return
	}
	g.line(mut b, '/* TODO print type ${t.type_name()} */ ${nl}')
}

fn print_fmt(t w.Type) string {
	return match t {
		.i8, .i16, .i32, .int { '%d' }
		.i64 { '%lld' }
		.isize { '%ld' }
		.u8, .u16, .u32 { '%u' }
		.u64 { '%llu' }
		.usize { '%lu' }
		.f32, .f64 { '%g' }
		.char { '%c' }
		else { '%d' }
	}
}

fn print_cast(t w.Type) string {
	return match t {
		.i64 { '(long long)' }
		.isize { '(long)' }
		.u64 { '(unsigned long long)' }
		.usize { '(unsigned long)' }
		.f32, .f64 { '(double)' }
		.char { '(int)' } // %c takes int
		.u8, .u16, .u32 { '(unsigned)' }
		else { '(int)' }
	}
}
