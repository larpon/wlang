// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings
$import w
$import w.ast
$import w.types

fn (g &Gen) gen_expr(id ast.ExprId) string {
	if id == ast.c_nothing {
		return '0'
	}
	e := g.a.expr_ref(id)
	return match e.kind {
		.basic_lit {
			g.gen_basic_lit(e)
		}
		.nil_lit {
			'((void*)0)'
		}
		.ident {
			g.gen_ident(e)
		}
		.context_expr {
			'(*${c_ctx_var})'@(g.allocator)
		}
		.group {
			'(${g.gen_expr(e.data.group.left)})'@(g.allocator)
		}
		.infix {
			g.gen_infix(e)
		}
		.prefix {
			g.gen_prefix(e)
		}
		.assign {
			g.gen_assign_expr(e)
		}
		.cast_expr {
			g.gen_cast(e)
		}
		.call {
			g.gen_call(e)
		}
		.member {
			g.gen_member(e)
		}
		.index {
			g.gen_index(e)
		}
		.struct_init {
			g.gen_struct_init(id, e)
		}
		.if_expr {
			g.gen_if_expr(id, e)
		}
		.array_init {
			g.gen_fixed_array_init(e)
		}
		.fn_expr {
			g.gen_fn_value(e)
		}
		.comptime_expr {
			g.gen_comptime_expr(e)
		}
		else {
			'/* TODO expr: ${int(e.kind)} */ 0'@(g.allocator)
		}
	}
}

fn (g &Gen) gen_cast(e &ast.Expr) string {
	ct := g.c_type(e.data.group.tid)
	inner :: g.a.expr(e.data.group.left)
	if g.types_reg.is_ref(g.unalias_type(g.resolve_type(e.data.group.tid))) {
		if inner.kind == .ident {
			if key := g.resolve_fn_key(inner.data.ident.value, inner.data.ident.scope_id) {
				if inner.data.ident.value !in g.local_types {
					return g.c_callback(key, ct)
				}
			}
		} else if inner.kind == .member {
			if key := g.method_value_key(e.data.group.left) {
				return g.c_callback(key, ct)
			}
		}
	}
	return '(${ct})(${g.gen_expr(e.data.group.left)})'@(g.allocator)
}

fn (g &Gen) gen_assign_expr(e &ast.Expr) string {
	left := g.a.expr(e.data.infix.left)
	if left.kind == .ident && left.data.ident.value == w.c_ignore_ident {
		// `_ := <right expr>`
		return '((void)(${g.gen_expr(e.data.infix.right)}))'@(g.allocator)
	}
	if g.is_from_context(e.data.infix.left) {
		g.owns_ctx = true
	}
	right := if e.data.infix.operator.kind == .assign {
		g.gen_expr_as(e.data.infix.right, g.infer(e.data.infix.left))
	} else {
		g.gen_expr(e.data.infix.right)
	}
	target := g.gen_expr(e.data.infix.left)
	if g.expr_has_call(e.data.infix.left) && g.expr_has_call(e.data.infix.right) {
		tmp := g.new_tmp()
		return '({ __typeof__(${target})* ${tmp} = &(${target}); *${tmp} ${e.data.infix.operator.lexeme} ${right}; })'@(g.allocator)
	}
	return '(${target} ${e.data.infix.operator.lexeme} ${right})'@(g.allocator)
}

// gen_comptime_expr emits a C form of a compile-time expression.
// HACK: TODO We leave a unresolved `$sizeof` expression for `cgen` to emit as `sizeof(<C type>)`... :( *urgh*
// See also: Cat.make_type_size_expr
fn (g &Gen) gen_comptime_expr(e &ast.Expr) string {
	if e.data.ct.ct_ident == .sizeof && e.data.ct.poly_args.len == 1 {
		return 'sizeof(${g.c_type(e.data.ct.poly_args[0])})'@(g.allocator)
	}
	panic('(${@code.file}:${@code.line}) unexpected compile time expression "${int(e.data.ct.ct_ident)}"')
}

fn (g &Gen) gen_basic_lit(e &ast.Expr) string {
	al := g.allocator
	lit := e.data.lit
	return match lit.lit_kind {
		.integer {
			if lit.lit_type in [4]types.Prim{.i64, .u64, .isize, .usize} {
				// 64 bit wide: `1 << 63` must not be computed in a C `int`
				'((${c_prim(lit.lit_type)})${c_integer_literal(lit.value, al)})'@(al)
			} else {
				c_integer_literal(lit.value, al)
			}
		}
		.float {
			v := lit.value.replace('_', '', al)
			f :: if v.contains('.') || v.contains('e') || v.contains('E') { v } else { '${v}.0'@(al) }
			// an `f32` literal keeps `f32` arithmetic in `f32`, as the VM computes it
			if lit.lit_type == .f32 {
				'${f}f'@(al)
			} else {
				f
			}
		}
		.bool {
			lit.value
		}
		.rune {
			c_char_literal(lit.value, al)
		}
		.string {
			g.gen_string_value(lit.value)
		}
		.cstring {
			'(char*)${c_string_literal(lit.value, al)}'@(al)
		}
	}
}

fn (g &Gen) gen_string_value(value string) string {
	lit :: c_string_literal(value, g.allocator)
	return 'W_STR(${lit}, ${value.len})'@(g.allocator)
}

fn (g &Gen) gen_ident(e &ast.Expr) string {
	al := g.allocator
	value := e.data.ident.value
	if value == 'nil' {
		return '((void*)0)'
	}
	if value in g.cur_captures {
		return g.capture_access(value)
	}
	if fv := g.foreign_vars[value] {
		if fv.symbol != '' {
			if fv.lib != '' {
				g.used_foreign_libs[fv.lib] = true
			}
			if fv.is_getter {
				return '(*${fv.symbol}())'@(al)
			}
			return fv.symbol
		}
	}
	if value !in g.local_types {
		if key := g.resolve_fn_key(value, e.data.ident.scope_id) {
			return g.unique_fn_c_name(key)
		}
	}
	if g.ref_params[value] {
		// `array`/`map` as references like in the VM
		name :: g.mangled_var(value)
		return '(*${name})'@(al)
	}
	if name := g.global_c_name(value, e.data.ident.scope_id) {
		return name
	}
	name :: g.mangled_var(value)
	return name
}

// gen_infix emits C style infix operator `e`.
fn (g &Gen) gen_infix(e &ast.Expr) string {
	if e.data.infix.operator.kind == .and || e.data.infix.operator.kind == .or {
		return g.gen_logical_chain(e)
	}
	chain := []ast.Expr{@allocator: g.allocator}
	chain << *e
	node := e.data.infix.left
	// NOTE: use loop to avoid stack overflows on long chains
	for g.a.expr_kind(node) == .infix {
		inner :: g.a.expr(node)
		if inner.data.infix.operator.kind == .and || inner.data.infix.operator.kind == .or {
			break
		}
		chain << inner
		node = inner.data.infix.left
	}
	res := CInfix{
		text: g.gen_expr(node)
	}
	for i := chain.len - 1; i >= 0; i-- {
		res = g.gen_binary(&chain[i], res)
	}
	chain.free()
	return res.text
}

struct CInfix {
	text    string
	flat    string // `text` *without* outer parentheses if `(<left> <flat_op> <right>)`
	flat_op string
}

// c_infix returns C code for `(<left.text> <op> <right>)`.
fn (g &Gen) c_infix(left CInfix, op string, right string) CInfix {
	al := g.allocator
	inner := if left.flat != '' && c_binop_group(left.flat_op) == c_binop_group(op) && c_binop_group(op) > 0 {
		'${left.flat} ${op} ${right}'@(al)
	} else {
		'${left.text} ${op} ${right}'@(al)
	}
	return CInfix{
		text:    '(${inner})'@(al)
		flat:    inner
		flat_op: op
	}
}

// c_binop_group returns the group of the left associative C operators of the same precedence of `op`, or `0`.
fn c_binop_group(op string) int {
	return match op {
		'*', '/', '%' { 1 }
		'+', '-' { 2 }
		'<<', '>>' { 3 }
		'&' { 4 }
		'^' { 5 }
		'|' { 6 }
		'&&' { 7 }
		'||' { 8 }
		else { 0 }
	}
}

// gen_binary emits C style non-logical infix operator `e` with the left side `left_infix`.
fn (g &Gen) gen_binary(e &ast.Expr, left_infix CInfix) CInfix {
	left := left_infix.text
	al := g.allocator
	ts := g.types_reg
	op := c_binop(e.data.infix.operator.lexeme)
	right := g.gen_expr(e.data.infix.right)
	// NOTE: string comparison cannot use C `==`/`!=` on the struct...
	lt := g.infer(e.data.infix.left)
	rt := g.infer(e.data.infix.right)
	l_str :: !ts.is_ref(lt) && (ts.kind_of(ts.unwrap_alias(lt)) == .string_type || ts.is_builtin_string(ts.unwrap_alias(lt)))
	r_str := !ts.is_ref(rt) && ts.kind_of(ts.unwrap_alias(rt)) == .string_type
	if l_str {
		if op == '==' {
			return CInfix{
				text: 'w_str_eq(${left}, ${right})'@(al)
			}
		}
		if op == '!=' {
			return CInfix{
				text: '(!w_str_eq(${left}, ${right}))'@(al)
			}
		}
		if op == '<' || op == '<=' || op == '>' || op == '>=' {
			return CInfix{
				text: '(w_str_cmp(${left}, ${right}) ${op} 0)'@(al)
			}
		}
	}
	// TODO: fix string concatenation (so `+` is not needed).

	// NOTE: convert != string operands via `str()` method:
	if op == '+' && (l_str || r_str) {
		return CInfix{
			text: 'w_str_cat(${g.stringify(e.data.infix.left)}, ${g.stringify(e.data.infix.right)})'@(al)
		}
	}

	if (op == '+' || op == '-') && ts.is_ref(lt) && !ts.is_ref(rt) {
		ltype :: g.c_type(lt)
		return CInfix{
			text: '((${ltype})((${c_ty_u8}*)(${left}) ${op} (${right})))'@(al)
		}
	}
	if e.data.infix.operator.lexeme == '>>>' {
		shifted :: '((${g.unsigned_c_type(lt)})(${left}) >> (${right}))'@(al)
		if narrow := g.narrow_int_c_type(op, lt, rt) {
			return CInfix{
				text: '((${narrow})${shifted})'@(al)
			}
		}
		return CInfix{
			text: shifted
		}
	}
	if s := g.mixed_int_cmp(op, left, right, lt, rt) {
		return CInfix{
			text: s
		}
	}
	if narrow := g.narrow_int_c_type(op, lt, rt) {
		return CInfix{
			text: '((${narrow})(${left} ${op} ${right}))'@(al)
		}
	}
	return g.c_infix(left_infix, op, right)
}

fn (g &Gen) gen_logical_chain(e &ast.Expr) string {
	al :: g.allocator
	expr_ids := []ast.Expr{cap: 8, @allocator: al}
	cur := *e
	for cur.kind == .infix && (cur.data.infix.operator.kind == .and || cur.data.infix.operator.kind == .or) {
		expr_ids << cur
		cur = g.a.expr(cur.data.infix.left)
	}
	result := CInfix{
		text: g.gen_expr(expr_ids[expr_ids.len - 1].data.infix.left)
	}
	for i := expr_ids.len - 1; i >= 0; i-- {
		node := expr_ids[i]
		result = g.gen_logical_operand(result, node)
	}
	expr_ids.free()
	return result.text
}

fn (g &Gen) gen_logical_operand(left_infix CInfix, node ast.Expr) CInfix {
	left := left_infix.text
	al := g.allocator
	op :: c_binop(node.data.infix.operator.lexeme)
	pb := strings.new_builder(128, al)
	g.flush_pending(pb)
	right :: g.gen_expr(node.data.infix.right)
	if g.pending.len == 0 {
		g.pending.write_bytes(pb)
		return g.c_infix(left_infix, op, right)
	}
	tmp_name :: g.new_tmp()
	g.line(pb, '${c_ty_bool} ${tmp_name} = ${left};')
	cond :: if node.data.infix.operator.kind == .and { tmp_name } else { '!${tmp_name}'@(al) }
	g.line(pb, 'if (${cond}) {')
	g.flush_pending(pb)
	g.indent++
	g.line(pb, '${tmp_name} = ${right};')
	g.indent--
	g.line(pb, '}')
	g.pending.write_bytes(pb)
	return CInfix{
		text: tmp_name
	}
}

fn (g &Gen) narrow_int_c_type(op string, lt types.TypeId, rt types.TypeId) ?string {
	ts := g.types_reg
	if op !in c_width_ops || ts.is_ref(lt) || ts.is_ref(rt) {
		return none
	}
	lb := ts.with_refs(ts.unwrap_alias(g.resolve_type(lt)), 0)
	rb := ts.with_refs(ts.unwrap_alias(g.resolve_type(rt)), 0)
	base := ts.combine_arithmetic_type(lb, rb)
	brec := ts.get(base)
	if brec.kind == .primitive && brec.data.prim.prim in c_narrow_primitives {
		return g.c_type(base)
	}
	return none
}

fn (g &Gen) mixed_int_cmp(op string, left string, right string, lt types.TypeId, rt types.TypeId) ?string {
	ts := g.types_reg
	if !(op == '<' || op == '<=' || op == '>' || op == '>=' || op == '==' || op == '!=') || ts.is_ref(lt)
		|| ts.is_ref(rt) {
		return none
	}
	lb := ts.get(ts.with_refs(ts.unwrap_alias(g.resolve_type(lt)), 0))
	rb := ts.get(ts.with_refs(ts.unwrap_alias(g.resolve_type(rt)), 0))
	if lb.kind == .primitive && rb.kind == .primitive {
		if lb.data.prim.prim.is_signed_integer() && rb.data.prim.prim.is_unsigned_integer() {
			return '${mixed_cmp_helper(op)}((${c_ty_i64})(${left}), (${c_ty_u64})(${right}))'@(g.allocator)
		}
		if lb.data.prim.prim.is_unsigned_integer() && rb.data.prim.prim.is_signed_integer() {
			// Swap operands (and the operator) to the (signed, unsigned) helper form.
			return '${mixed_cmp_helper(swap_cmp_op(op))}((${c_ty_i64})(${right}), (${c_ty_u64})(${left}))'@(g.allocator)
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
		else { panic('(${@code.file}:${@code.line}) no mixed comparison helper for operator "${op}"') }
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
		else { panic('(${@code.file}:${@code.line}) no swapped operator for "${op}"') }
	}
}

fn (g &Gen) unsigned_c_type(t types.TypeId) string {
	ts := g.types_reg
	base :: ts.get(ts.with_refs(ts.unwrap_alias(g.resolve_type(t)), 0))
	if base.kind == .primitive {
		return match base.data.prim.prim {
			.i8, .u8 { c_ty_u8 }
			.i16, .u16 { c_ty_u16 }
			.i64, .u64 { c_ty_u64 }
			.isize, .usize { c_ty_usize }
			else { c_ty_u32 }
		}
	}
	return c_ty_u32
}

fn (g &Gen) str_method_key(id ast.ExprId) ?string {
	ts := g.types_reg
	raw := g.infer(id)
	t := ts.unwrap_alias(raw)
	if !ts.is_ref(t) && ts.kind_of(t) == .string_type {
		return none
	}
	if key := g.method_key_for(raw, w.c_str_method) {
		return key
	}
	return g.method_key_for(t, w.c_str_method)
}

// stringify returns C producing a `w_string` for `id` (identity for strings, else its `str()` method).
fn (g &Gen) stringify(id ast.ExprId) string {
	al := g.allocator
	if key := g.str_method_key(id) {
		if fe := g.find_fn_data(key) {
			recv :: g.coerce_arg(id, g.effective_param_type(fe, 0))
			return '${g.unique_fn_c_name(key)}(${c_ctx_var}, ${recv}, ${c_ctx_var}->${c_field(w.c_allocator_field, al)})'@(al)
		}
	}
	return g.gen_expr(id)
}

pub struct AmpDepthRetRes {
	depth int
	inner ast.ExprId
}

pub fn (g &Gen) amp_depth(e &ast.Expr) AmpDepthRetRes {
	depth := 1
	cur_id := e.data.prefix.right
	for {
		ce := g.a.expr(cur_id)
		if ce.kind == .prefix && ce.data.prefix.operator.lexeme == '&' {
			depth += 1
			cur_id = ce.data.prefix.right
			continue
		}
		break
	}
	return AmpDepthRetRes{
		depth: depth
		inner: cur_id
	}
}

pub fn (g &Gen) is_from_context(id ast.ExprId) bool {
	e :: g.a.expr(id)
	match e.kind {
		.context_expr {
			return true
		}
		.member {
			return g.is_from_context(e.data.ident.left)
		}
		.index {
			return g.is_from_context(e.data.index.left)
		}
		.group {
			return g.is_from_context(e.data.group.left)
		}
		else {
			return false
		}
	}
}

fn (g &Gen) gen_prefix(e &ast.Expr) string {
	al := g.allocator
	ts := g.types_reg
	op :: if e.data.prefix.operator.lexeme == 'not' { '!' } else { e.data.prefix.operator.lexeme }
	right := g.a.expr(e.data.prefix.right)
	if e.data.prefix.operator.lexeme == '&' && g.is_from_context(e.data.prefix.right) {
		g.owns_ctx = true
	}
	// `&&ident`, `&&&&ident`, ... N derefs (even depth 2N)
	if e.data.prefix.operator.lexeme == '&' {
		amp :: g.amp_depth(e)
		if amp.depth % 2 == 0 && g.a.expr(amp.inner).kind == .ident {
			return '(${'*'.repeat(amp.depth / 2, al)}${g.gen_expr(amp.inner)})'@(al)
		}
	}
	if e.data.prefix.operator.lexeme == '&' && right.kind == .struct_init {
		// heap allocated struct `&T{...}` allocate via `context` or a user supplied `@allocator:`
		t := g.infer(e.data.prefix.right)
		ct :: g.c_type(t)
		tmp_name :: g.new_tmp()
		alloc :: g.unique_fn_c_name('${w.c_mem_scope_id}.${w.c_allocator_ident}.alloc')
		alloc_arg :: if kv := g.a.at_allocator_field(right) {
			g.gen_expr(kv.value)
		} else {
			'${c_ctx_var}->${c_field(w.c_allocator_field, al)}'@(al)
		}

		// an enum has no fields to init so use first declared field
		init_value := ''
		enum_t := ts.unwrap_alias(t)
		if ts.kind_of(enum_t) == .enum_type && ts.get(enum_t).refs == 0 {
			erec :: ts.get(enum_t)
			ed :: g.enum_decl_in(erec.data.en.ident, erec.data.en.scope_id) or {
				panic('(${@code.file}:${@code.line}) no declaration of enum "${erec.data.en.ident}" in "${erec.data.en.scope_id}"')
			}
			if ed.enum_fields.len == 0 {
				panic('(${@code.file}:${@code.line}) enum "${ed.ident}" has no fields to allocate with `&`')
			}
			init_value = '${g.enum_c_name(ed.ident, ed.scope_id)}_${ed.enum_fields[0].ident}'@(al)
		} else {
			init_value = g.gen_expr(e.data.prefix.right)
		}
		return '({ ${ct}* ${tmp_name} = (${ct}*)${alloc}(${c_ctx_var}, ${alloc_arg}, sizeof(${ct})); *${tmp_name} = ${init_value}; ${tmp_name}; })'@(al)
	}
	if op == '~' || op == '-' {
		// C promotes narrow ints to `int`, cast back to wrap like the other backends
		rt :: g.infer(e.data.prefix.right)
		if !ts.is_ref(rt) {
			base :: ts.with_refs(ts.unwrap_alias(g.resolve_type(rt)), 0)
			brec :: ts.get(base)
			if brec.kind == .primitive && brec.data.prim.prim in c_narrow_primitives {
				return '((${g.c_type(base)})(${op}${g.gen_expr(e.data.prefix.right)}))'@(al)
			}
		}
	}
	return '(${op}${g.gen_expr(e.data.prefix.right)})'@(al)
}

fn (g &Gen) gen_member(e &ast.Expr) string {
	al := g.allocator
	ts := g.types_reg
	ident := e.data.ident.value
	left := g.a.expr(e.data.ident.left)

	cat_t := g.a.expr_type(e.data.ident.left)
	is_value :: cat_t > 0 && ts.kind_of(ts.unwrap_alias(cat_t)) != .enum_type
	if !is_value && left.kind == .ident {
		if enum_name := g.enum_c_type_name(left.data.ident.value, left.data.ident.scope_id) {
			return '${enum_name}_${ident}'@(al)
		}
	}
	// `module.Enum.field` (e.g. `mem.AllocatorMode.alloc`)
	if !is_value {
		if name := g.module_enum_field(e) {
			return name
		}
	}
	// `module.const` (e.g. `math.pi`) and `module.fn` as a value (e.g. `term.gray`)
	if !is_value && left.kind == .ident {
		if name := g.module_member(left, ident) {
			return name
		}
		if module_scope := g.module_scope_id(left) {
			key := '${module_scope}.${ident}'@(al)
			if g.fn_keys[key] {
				return g.unique_fn_c_name(key)
			}
		}
	}
	left_t := g.infer(e.data.ident.left)
	base := ts.with_refs(ts.unwrap_alias(left_t), 0)
	brec := ts.get(base)
	// `.len` on a fixed array is known at compile time
	if ident == 'len' && brec.kind == .fixed_array {
		n :: if brec.data.fa.len < 0 { 0 } else { brec.data.fa.len }
		return '${n}'@(al)
	}
	// A method used as a value (e.g. `x := recv.method`)
	is_field :: (brec.kind == .struct_type || brec.kind == .union_type) && ts.has_field(base, ident)
	if !is_field {
		if key := g.method_key_for(left_t, ident) {
			return g.unique_fn_c_name(key)
		}
		if key := g.method_key_for(ts.unwrap_alias(left_t), ident) {
			return g.unique_fn_c_name(key)
		}
	}
	return '${g.member_prefix(g.gen_expr(e.data.ident.left), left_t)}${c_field(ident, al)}'@(al)
}

pub fn (g &Gen) module_member(mod_ident ast.Expr, ident string) ?string {
	mod_key :: g.facts.module_key_of(mod_ident.data.ident.value, mod_ident.data.ident.scope_id) or { return none }
	module_scope := g.facts.modules[mod_key].code_ast.scope_id
	obj := g.facts.find_object(ident, module_scope)
	if !obj.found() {
		return none
	}
	for mk, m in g.facts.modules {
		if mk != mod_key {
			continue
		}
		for sid in m.code_ast.body {
			stmt := m.code_ast.stmt(sid)
			if stmt.kind == .decl && stmt.data.decl.ident == ident {
				if m.code_ast.expr(stmt.data.decl.value).kind == .fn_expr {
					return none
				}
				return g.global_c_names['${stmt.data.decl.scope_id}.${ident}'@(g.allocator)] or { return none }
			}
		}
	}
	return none
}

fn (g &Gen) module_enum_field(e &ast.Expr) ?string {
	ts := g.types_reg
	leftmost := g.a.expr(g.a.left_most(e.data.ident.left))
	left := g.a.expr(e.data.ident.left)
	if leftmost.kind == .ident && left.kind == .member {
		key := g.module_scope_id(leftmost) or { return none }
		enum_type_name := left.data.ident.value
		type_obj := g.facts.find_type(enum_type_name, key)
		if type_obj > 0 {
			resolved := g.facts.resolve_type(type_obj, key, alias: true)
			rrec :: ts.get(resolved)
			if rrec.kind == .enum_type && ts.has_field(resolved, e.data.ident.value) {
				return '${g.enum_c_name(rrec.data.en.ident, rrec.data.en.scope_id)}_${e.data.ident.value}'@(g.allocator)
			}
		}
	}
	return none
}

fn (g &Gen) enum_c_type_name(ident string, scope_id string) ?string {
	al := g.allocator
	ts := g.types_reg
	key := 'ref:${scope_id}|${ident}'
	if cached := g.enum_c_names[key] {
		context.@allocator.free(key.str)
		if cached == '' {
			return none
		}
		return cached
	}
	name := ''
	t := g.facts.find_type(ident, scope_id)
	if t > 0 {
		resolved := g.facts.resolve_type(t, scope_id, alias: true)
		rrec := ts.get(resolved)
		if rrec.kind == .enum_type && rrec.refs == 0 {
			name = g.enum_c_name(rrec.data.en.ident, rrec.data.en.scope_id)
		}
	}
	g.enum_c_names[key.clone(al)] = name
	context.@allocator.free(key.str)
	if name == '' {
		return none
	}
	return name
}

fn (g &Gen) gen_index(e &ast.Expr) string {
	al := g.allocator
	ts := g.types_reg
	left_t := g.infer(e.data.index.left)
	base := ts.with_refs(ts.unwrap_alias(left_t), 0)
	brec :: ts.get(base)
	left := g.gen_expr(e.data.index.left)
	idx :: g.gen_expr(e.data.index.right)
	// `&void`
	if ts.is_voidptr(ts.unwrap_alias(left_t)) {
		return '((${c_ty_u8}*)(${left}))[${idx}]'@(al)
	}

	refs :: ts.get(ts.unwrap_alias(left_t)).refs
	if refs > 0 && !(refs == 1 && (brec.kind == .array || brec.kind == .fixed_array || brec.kind == .map_type)) {
		return '(${left})[${idx}]'@(al)
	}

	if brec.kind == .array {
		et :: g.c_ptr_type(brec.data.wrap.value_type)
		arr_p := ''
		if ts.is_ref(g.unalias_type(left_t)) {
			arr_p = '(${left})'@(al)
		} else if g.is_addressable_arg(e.data.index.left) {
			// an addressable array is not copied
			arr_p = '&(${left})'@(al)
		}
		if arr_p != '' {
			if !g.bounds_checking() || e.data.index.is_checked {
				if g.a.expr_kind(e.data.index.left) == .ident {
					return '(*(${et})((uint8_t*)(${arr_p})->data + (int64_t)(${idx}) * (${arr_p})->elem_size))'@(al)
				}
				n := g.new_tmp()
				return '(*({ const w_array* ${n}a = ${arr_p}; (${et})((uint8_t*)${n}a->data + (int64_t)(${idx}) * ${n}a->elem_size); }))'@(al)
			}
			n :: g.new_tmp()
			return '(*({ const w_array* ${n}a = ${arr_p}; int64_t ${n}i = (${idx}); if (${n}i < 0 || ${n}i >= ${n}a->len) w_array_oob(${n}i, ${n}a->len); (${et})((uint8_t*)${n}a->data + ${n}i * ${n}a->elem_size); }))'@(al)
		}
		return '(*(${et})w_array_at(${left}, ${idx}))'@(al)
	}

	if brec.kind == .fixed_array {
		// TODO: fixed array *member of a `@[foreign]` struct* is a C array in the real C type??
		left_expr :: g.a.expr(e.data.index.left)
		if left_expr.kind == .member {
			owner := ts.get(ts.with_refs(ts.unwrap_alias(g.infer(left_expr.data.ident.left)), 0))
			if owner.kind == .struct_type {
				if g.foreign_types[owner.data.st.ident] {
					return '(${left})[${idx}]'@(al)
				}
			}
		}
		return '${g.member_prefix(left, left_t)}data[${idx}]'@(al)
	}

	if brec.kind == .string_type {
		return '${g.member_prefix(left, left_t)}str[${idx}]'@(al)
	}
	return '(${left})[${idx}]'@(al)
}

pub fn (g &Gen) fixed_array_type(e &ast.Expr) types.TypeId {
	ts := g.types_reg
	ai :: e.data.array_ini
	if ts.kind_of(ai.tid) == .fixed_array {
		return ai.tid
	}
	n := ai.exprs.len
	if ai.len_id != ast.c_nothing {
		le := g.a.expr(ai.len_id)
		if le.kind == .basic_lit && le.data.lit.lit_kind == .integer {
			n = le.data.lit.value.replace('_', '', g.allocator).int()
		}
	}
	return ts.add_fixed_array(ai.tid, n, ast.c_nothing)
}

fn (g &Gen) gen_fixed_array_init(e &ast.Expr) string {
	al := g.allocator
	fa := g.fixed_array_type(e)
	name :: g.fixed_array_name(fa)
	fa_rec :: g.types_reg.get(fa)
	n :: if fa_rec.data.fa.len < 0 { 0 } else { fa_rec.data.fa.len }
	fill := if e.data.array_ini.init_id != ast.c_nothing { g.gen_expr(e.data.array_ini.init_id) } else { '' }
	if n == 0 {
		return '((${name}){0})'@(al)
	}
	elems := strings.new_builder(64, al)
	for i in 0..n {
		if i > 0 {
			elems.write_string(', ')
		}
		if i < e.data.array_ini.exprs.len {
			elems.write_string(g.gen_expr(e.data.array_ini.exprs[i]))
		} else if e.data.array_ini.init_id != ast.c_nothing {
			elems.write_string(fill)
		} else {
			panic('(${@code.file}:${@code.line}) fixed array init with ${e.data.array_ini.exprs.len} of ${n} elements should have been filled by the CAT')
		}
	}
	return '((${name}){ .data = { ${elems.clone(al)} } })'@(al)
}

struct FindStructOrUnionTypeRetRes {
	ai  int
	sid ast.StmtId
}

fn (g &Gen) find_struct_or_union_type(ident string, t types.TypeId) ?FindStructOrUnionTypeRetRes {
	name_clashes :: g.clashing_type_names[ident]
	resolved := g.types_reg.with_refs(g.resolve_type(t), 0)
	rrec :: g.types_reg.get(resolved)
	want_scope :: if rrec.kind == .struct_type || rrec.kind == .union_type { rrec.data.st.scope_id } else { '' }
	saved_ai_6 := g.ai
	defer {
		g.set_ai(saved_ai_6)
	}
	for i, ai in g.all_asts {
		g.set_ai(i)
		for sid in ai.body {
			stmt := g.a.stmt(sid)
			if stmt.kind == .struct_decl && g.a.struct_decl_data(stmt).ident == ident {
				if name_clashes && g.a.struct_decl_data(stmt).scope_id != want_scope {
					continue
				}
				return FindStructOrUnionTypeRetRes{
					ai:  i
					sid: sid
				}
			}
		}
	}
	g.set_ai(saved_ai_6)
	return none
}

fn (g &Gen) init_c_name(e &ast.Expr) string {
	si := e.data.struct_ini
	if g.clashing_type_names[si.value] {
		scope_id := if si.origin_scope_id != '' { si.origin_scope_id } else { g.cur_scope }
		t := g.facts.find_type(si.value, scope_id)
		if t > 0 {
			return g.clash_safe_c_name(si.value, t)
		}
	}
	return g.type_c_name(si.value)
}

fn (g &Gen) gen_struct_init(id ast.ExprId, e &ast.Expr) string {
	al := g.allocator
	prim := types.prim_from_ident(e.data.struct_ini.value)
	if prim != .unknown && e.data.struct_ini.kvs.len == 0 {
		return '((${g.c_type(g.types_reg.add_primitive(prim))})0)'@(al)
	}
	ct :: g.init_c_name(e)
	parts := strings.new_builder(64, al)
	n := 0
	for kv in e.data.struct_ini.kvs {
		key :: g.a.expr(kv.key)
		fname := if key.kind == .ident { key.data.ident.value } else { '' }
		if fname.starts_with('@') && e.data.struct_ini.value != w.c_builtin_context_ident {
			// `@` keys (e.g. the `@allocator:` in a heap init) are semi-magic fields but a real one on `context`
			continue
		}
		if n > 0 {
			parts.write_string(', ')
		}
		field_type :: g.types_reg.field_type(g.types_reg.with_refs(g.unalias_type(g.infer(id)), 0), fname)
		parts.write_string('.${c_field(fname, al)} = ${g.gen_expr_as(kv.value, field_type)}')
		n++
	}
	if n == 0 {
		return '((${ct}){0})'@(al)
	}
	return '((${ct}){ ${parts.clone(al)} })'@(al)
}

fn (g &Gen) gen_branch_value(value ast.ExprId, if_type types.TypeId) string {
	ts := g.types_reg
	value_s := g.gen_expr(value)
	if if_type <= 0 || ts.is_untyped(if_type) {
		return value_s
	}
	target :: g.unalias_type(g.resolve_type(if_type))
	value_type :: g.unalias_type(g.infer(value))
	if value_type <= 0 || target == value_type || ts.kind_of(target) != .primitive
		|| ts.kind_of(value_type) != .primitive {
		return value_s
	}
	return '(${g.c_type(target)})(${value_s})'@(g.allocator)
}

fn (g &Gen) gen_if_expr(id ast.ExprId, e &ast.Expr) string {
	al := g.allocator
	ie := e.data.if
	// Ternary form for simple `if cond { a } else { b }` expressions
	if ie.match_expr == ast.c_nothing && ie.unwrap_ident == '' && ie.elseif.len == 0 && ie.else_id != ast.c_nothing {
		if a := g.single_block_expr(ie.body) {
			if b := g.single_block_expr(ie.else_id) {
				if !g.is_call_to_no_return(a) && !g.is_call_to_no_return(b) && !g.expr_has_or_unwrap(a)
					&& !g.expr_has_or_unwrap(b) {
					if_type :: g.a.expr_type(id)
					return '((${g.gen_expr(ie.cond)}) ? (${g.gen_branch_value(a, if_type)}) : (${g.gen_branch_value(b, if_type)}))'@(al)
				}
			}
		}
	}
	// .. or statement expression
	t := g.a.expr_type(id)
	if t <= 0 || g.types_reg.is_untyped(t) {
		t = g.infer_if_result(e)
	}
	tmp_name := g.new_tmp()
	sb := strings.new_builder(256, al)
	saved :: g.indent
	g.indent = 0
	sb.write_string('({ ${g.c_type(t)} ${tmp_name};')
	tb := strings.new_builder(256, al)
	g.gen_if(tb, e, tmp_name)
	sb.write_string(' ')
	for c in tb {
		sb.write_byte(if c == `\n` { ` ` } else { c })
	}
	sb.write_string(' ${tmp_name}; })')
	g.indent = saved
	return sb.clone(al)
}

fn (g &Gen) expr_has_or_unwrap(id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	e := g.a.expr(id)
	match e.kind {
		.call {
			if e.data.call.propagate != .none || e.data.call.or_block != ast.c_nothing {
				return true
			}
			for arg in e.data.call.exprs {
				if g.expr_has_or_unwrap(arg) {
					return true
				}
			}
			return g.expr_has_or_unwrap(e.data.call.left)
		}
		.index {
			if e.data.index.or_block != ast.c_nothing {
				return true
			}
			return g.expr_has_or_unwrap(e.data.index.left) || g.expr_has_or_unwrap(e.data.index.right)
		}
		.infix, .assign {
			return g.expr_has_or_unwrap(e.data.infix.left) || g.expr_has_or_unwrap(e.data.infix.right)
		}
		.prefix {
			return g.expr_has_or_unwrap(e.data.prefix.right)
		}
		.group, .cast_expr {
			return g.expr_has_or_unwrap(e.data.group.left)
		}
		.member {
			return g.expr_has_or_unwrap(e.data.ident.left)
		}
		.string_inter {
			for x in g.a.sinter_data(e).exprs {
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

// expr_has_call returns `true` if the expression `id` contains a call.
fn (g &Gen) expr_has_call(id ast.ExprId) bool {
	if id == ast.c_nothing {
		return false
	}
	e := g.a.expr(id)
	return match e.kind {
		.call {
			true
		}
		.index {
			g.expr_has_call(e.data.index.left) || g.expr_has_call(e.data.index.right)
		}
		.infix, .assign {
			g.expr_has_call(e.data.infix.left) || g.expr_has_call(e.data.infix.right)
		}
		.prefix {
			g.expr_has_call(e.data.prefix.right)
		}
		.group, .cast_expr {
			g.expr_has_call(e.data.group.left)
		}
		.member {
			g.expr_has_call(e.data.ident.left)
		}
		.string_inter {
			true
		}
		else {
			false
		}
	}
}

fn (g &Gen) single_block_expr(body_id ast.StmtId) ?ast.ExprId {
	body :: g.a.stmt(body_id)
	if body.kind == .block {
		if body.data.block.body.len == 1 {
			st :: g.a.stmt(body.data.block.body[0])
			if st.kind == .expr_stmt {
				return st.data.es.expr
			}
		}
	}
	return none
}

fn (g &Gen) last_block_expr(body_id ast.StmtId) ?ast.ExprId {
	body :: g.a.stmt(body_id)
	if body.kind == .block {
		if body.data.block.body.len > 0 {
			st :: g.a.stmt(body.data.block.body[body.data.block.body.len - 1])
			if st.kind == .expr_stmt {
				return st.data.es.expr
			}
		}
	}
	return none
}

pub fn (g &Gen) infer_if_result(e &ast.Expr) types.TypeId {
	if t := g.branch_result_type(e.data.if.body) {
		return t
	}
	for elif in e.data.if.elseif {
		if t := g.branch_result_type(elif.body) {
			return t
		}
	}
	if t := g.branch_result_type(e.data.if.else_id) {
		return t
	}
	return g.types_reg.tid_unknown()
}

// branch_result_type returns the type of the branch block's *last* expression, if it has one.
fn (g &Gen) branch_result_type(body_id ast.StmtId) ?types.TypeId {
	if body_id == ast.c_nothing {
		return none
	}
	ex := g.last_block_expr(body_id) or { return none }
	t := g.infer(ex)
	if g.types_reg.is_nil(t) {
		return g.types_reg.with_refs(g.types_reg.tid_void(), 1)
	}
	return t
}

fn (g &Gen) gen_call(e &ast.Expr) string {
	if e.data.call.is_spawn {
		return g.gen_spawn(e)
	}
	if e.data.call.propagate != .none || e.data.call.or_block != ast.c_nothing {
		if crt := g.call_return_type(e) {
			if is_opt_res(g.types_reg, crt) {
				return g.unwrap_call_into_temp(*e, crt)
			}
		}
	}
	raw :: g.gen_call_raw(e)
	if e.data.call.propagate == .none && e.data.call.or_block == ast.c_nothing {
		if crt := g.call_return_type(e) {
			if is_opt_res(g.types_reg, crt) {
				return '(${raw}).${c_res_val}'@(g.allocator)
			}
		}
	}
	return raw
}

fn (g &Gen) gen_call_raw(e &ast.Expr) string {
	al := g.allocator
	ts := g.types_reg
	callee := g.a.expr(e.data.call.left)
	if ast.is_closure_free_call(callee) {
		return g.gen_closure_free(e.data.call.exprs[0])
	}
	// Named function or method?
	if callee.kind == .ident {
		if key := g.resolve_fn_key(callee.data.ident.value, callee.data.ident.scope_id) {
			if g.unique_fn_c_name(key) !in g.closure_envs {
				return g.emit_resolved_call(key, e.data.call.exprs)
			}
		}
	} else if callee.kind == .member {
		if key := g.member_call_key(e.data.call.left, &callee) {
			return g.emit_resolved_call(key, e.data.call.exprs)
		}
		g.check_member_call_field(&callee)
	}

	// *all* W functions take `context` as first param...
	args := strings.new_builder(64, al)
	callee_type := ts.unwrap_alias(g.resolve_type(g.infer(e.data.call.left)))
	crec :: ts.get(callee_type)
	// ... C fn pointers (`@[c_abi]`) do not
	is_c_abi :: crec.kind == .fn_type && crec.data.fnt.is_c_abi
	if !is_c_abi {
		args.write_string(c_ctx_var)
	}
	if crec.kind == .fn_type {
		for i, arg in e.data.call.exprs {
			if !is_c_abi || i > 0 {
				args.write_string(', ')
			}
			if i < crec.data.fnt.params.len && !crec.data.fnt.params[i].is_variadic {
				args.write_string(g.coerce_arg(arg, g.promote_ref_param_type(crec.data.fnt.params[i].tid)))
			} else {
				args.write_string(g.gen_expr(arg))
			}
		}
	} else {
		for arg in e.data.call.exprs {
			args.write_string(', ')
			args.write_string(g.gen_expr(arg))
		}
	}
	callee_c := g.gen_expr(e.data.call.left)
	if callee.kind == .cast_expr {
		callee_c = '(${callee_c})'@(al)
	}
	return '${callee_c}(${args.clone(al)})'@(al)
}

fn (g &Gen) check_member_call_field(e &ast.Expr) {
	ts := g.types_reg
	recv := ts.with_refs(ts.unwrap_alias(g.resolve_type(g.infer(e.data.ident.left))), 0)
	rrec :: ts.get(recv)
	if (rrec.kind == .struct_type || rrec.kind == .union_type) && ts.has_field(recv, e.data.ident.value) {
		return
	}
	panic('(${@code.file}:${@code.line}) no method "${e.data.ident.value}" (or field) declared for "${ts.ident(recv)}", in scope "${g.all_asts[g.ai].scope_id}"')
}

fn (g &Gen) emit_resolved_call(key string, arg_ids []ast.ExprId) string {
	al := g.allocator
	ts := g.types_reg
	fe := g.find_fn_data(key) or { return '0 /* unresolved fn ${key} */'@(al) }
	f :: fe
	name := g.unique_fn_c_name(key)
	cast := ''
	from_header := false
	if f.foreign_lib != '' {
		g.used_foreign_libs[f.foreign_lib] = true
		foreign_sym :: if f.foreign_symbol != '' { f.foreign_symbol } else { f.value }
		if is_c_ident(foreign_sym) {
			name = foreign_sym
		}
		if is_c_ident(foreign_sym) && g.foreign_lib_has_include(f.foreign_lib) {
			from_header = true
			if f.return_tid != types.c_tid_nothing {
				ct :: g.c_type(f.return_tid)
				if ct != c_ty_void {
					cast = '(${ct})'@(al)
				}
			}
		}
	}
	args := strings.new_builder(64, al)
	n := 0
	if f.foreign_lib == '' {
		args.write_string(c_ctx_var) // implicit `context` except `$foreign`
		n++
	}
	for i, arg in arg_ids {
		if n > 0 {
			args.write_string(', ')
		}
		n++
		if i < f.params.len {
			ptype := g.effective_param_type(fe, i)
			s := g.coerce_arg(arg, ptype)
			if from_header && ts.is_ref(g.resolve_type(ptype)) {
				args.write_string('(${c_ty_void}*)${s}')
			} else {
				args.write_string(s)
			}
		} else {
			args.write_string(g.gen_expr(arg))
		}
	}
	if f.attributes.has(w.c_attr_no_macro) {
		// parenthesized name does not expand a C function like macro
		return '${cast}(${name})(${args.clone(al)})'@(al)
	}
	return '${cast}${name}(${args.clone(al)})'@(al)
}

fn (g &Gen) coerce_arg(arg ast.ExprId, ptype types.TypeId) string {
	al := g.allocator
	ts := g.types_reg
	pt := g.resolve_type(ptype)
	at := g.infer(arg)
	prec :: ts.get(pt)
	arec := ts.get(at)
	// A fixed-array argument, passed to a dynamic array parameter (is currently a variadic call) is passed as a "view".
	if prec.kind == .array && arec.kind == .fixed_array {
		elem_c :: g.c_type(prec.data.wrap.value_type)
		n :: arec.data.fa.len
		amp :: if prec.refs > 0 { '&' } else { '' }
		if n <= 0 {
			// Empty var arg = an empty view. (Do not emit a zero length C fixed array (`int x[0]`))
			return '(${amp}(${c_ty_array}){ .data = (void*)0, .len = 0, .cap = 0, .elem_size = sizeof(${elem_c}) })'@(al)
		}
		s := g.gen_expr(arg)
		return '(${amp}(${c_ty_array}){ .data = (void*)(${s}).data, .len = ${n}, .cap = ${n}, .elem_size = sizeof(${elem_c}) })'@(al)
	}
	if_id := g.if_arg(arg)
	if if_id != ast.c_nothing && ts.is_ref(g.unalias_type(pt)) && !ts.is_ref(g.unalias_type(at)) && g.passes_by_ref(at) {
		// array or map of the taken branch is passed by reference
		g.ref_arg_depth++
		ref := g.gen_if_ref(if_id, at)
		g.ref_arg_depth--
		if g.ref_arg_depth == 0 {
			for decl in g.ref_tmps {
				g.line(g.pending, decl)
			}
			g.ref_tmps.clear()
		}
		return ref
	}
	s :: g.gen_expr(arg)
	// NOTE: an alias like `alias PtRef = &Pt` is a reference
	pt_is_ref :: ts.is_ref(g.unalias_type(pt))
	at_is_ref := ts.is_ref(g.unalias_type(at))
	if pt_is_ref && !at_is_ref && !ts.is_nil(at) {
		if !g.is_addressable_arg(arg) {
			return '((${g.c_type(at)}[1]){ ${s} })'@(al)
		}
		if g.is_from_context(arg) {
			g.owns_ctx = true
		}
		return '(&(${s}))'@(al)
	}
	if !pt_is_ref && at_is_ref {
		return '(*(${s}))'@(al)
	}
	// C `char` and `uint8_t` pointers differ in signedness
	if prec.refs == 1 && arec.refs == 1 && g.is_char_or_u8_ref_pair(pt, at) {
		return '((${g.c_type(pt)})${s})'@(al)
	}
	return s
}

struct RefAssign {
	tid          types.TypeId
	unwrap_ident string // var of `if x := ...` which is NOT valid after the `if`
}

// if_arg returns the `if` expression `arg` is, also in parentheses, or `ast.c_nothing`.
pub fn (g &Gen) if_arg(arg ast.ExprId) ast.ExprId {
	e := g.a.expr(arg)
	if e.kind == .group && e.data.group.tid == 0 {
		return g.if_arg(e.data.group.left)
	}
	return if e.kind == .if_expr { arg } else { ast.c_nothing }
}

// gen_if_ref returns C code of the address of the value of the `if` expression `if_id` of type `t`.
fn (g &Gen) gen_if_ref(if_id ast.ExprId, t types.TypeId) string {
	al := g.allocator
	e := g.a.expr(if_id)
	ptr := g.new_tmp()
	g.ref_assigns[ptr] = RefAssign{
		tid:          t
		unwrap_ident: e.data.if.unwrap_ident
	}
	tb := strings.new_builder(256, al)
	saved :: g.indent
	g.indent = 0
	g.gen_if(tb, &e, ptr)
	g.indent = saved
	g.ref_assigns.delete(ptr)
	sb := strings.new_builder(256, al)
	sb.write_string('({ ${g.c_type(g.types_reg.ref_up(t))} ${ptr};')
	sb.write_string(' ')
	for c in tb {
		sb.write_byte(if c == `\n` { ` ` } else { c })
	}
	sb.write_string(' ${ptr}; })')
	return sb.clone(al)
}

// gen_branch_ref returns C code of the address of `value`, the value of the branch `body` of `gen_if_ref`.
fn (g &Gen) gen_branch_ref(value ast.ExprId, body ast.StmtId, ra RefAssign) string {
	if g.if_arg(value) != ast.c_nothing {
		return g.gen_if_ref(g.if_arg(value), ra.tid)
	}
	if g.is_addressable_arg(value) && !g.is_branch_var(value, body, ra.unwrap_ident) {
		return '(&(${g.gen_expr(value)}))'@(g.allocator)
	}
	return g.gen_ref_tmp(value, ra.tid)
}

// gen_ref_tmp returns C code of the address of a temporary of type `t` with the value `value`.
fn (g &Gen) gen_ref_tmp(value ast.ExprId, t types.TypeId) string {
	tmp := g.new_tmp()
	g.ref_tmps << '${g.c_decl(t, tmp)};'@(g.allocator)
	return '(${tmp} = ${g.gen_expr_as(value, t)}, &${tmp})'@(g.allocator)
}

// is_branch_var returns `true` if `value` is a variable declared in the branch `body`, or a field or an element of
// one, or the variable `unwrap_ident` of `if x := ...`. Its address is not valid after the `if`.
fn (g &Gen) is_branch_var(value ast.ExprId, body ast.StmtId, unwrap_ident string) bool {
	e := g.a.expr(value)
	match e.kind {
		.group {
			return g.is_branch_var(e.data.group.left, body, unwrap_ident)
		}
		.member {
			return g.is_branch_var(e.data.ident.left, body, unwrap_ident)
		}
		.index {
			return g.is_branch_var(e.data.index.left, body, unwrap_ident)
		}
		.ident {
			name := e.data.ident.value
			if name == unwrap_ident {
				return true
			}
			st := g.a.stmt(body)
			if st.kind == .block {
				for sid in st.data.block.body {
					s := g.a.stmt(sid)
					if s.kind == .decl && s.data.decl.ident == name {
						return true
					}
				}
			}
			return false
		}
		else {
			return false
		}
	}
}

// gen_expr_as returns C code of `value` for a target of type `target`.
// TODO: fix this horrible array or map ref value once and for all (see also `Cat.can_assign`).
fn (g &Gen) gen_expr_as(value ast.ExprId, target types.TypeId) string {
	ts := g.types_reg
	if target <= 0 {
		return g.gen_expr(value)
	}
	target_type :: g.unalias_type(g.resolve_type(target))
	value_type :: g.unalias_type(g.infer(value))
	if ts.get(target_type).refs == 1 && ts.get(value_type).refs == 0 {
		kind :: ts.kind_of(value_type)
		if (kind == .array || kind == .map_type) && ts.kind_of(ts.with_refs(target_type, 0)) == kind {
			return g.coerce_arg(value, target)
		}
	}
	return g.gen_expr(value)
}

// is_char_or_u8_ref_pair returns `true` if one of `a` and `b` is `&char` and the other `&u8`.
fn (g &Gen) is_char_or_u8_ref_pair(a types.TypeId, b types.TypeId) bool {
	ts := g.types_reg
	rec_a :: ts.get(ts.with_refs(a, 0))
	rec_b :: ts.get(ts.with_refs(b, 0))
	if rec_a.kind != .primitive || rec_b.kind != .primitive {
		return false
	}
	prim_a :: rec_a.data.prim.prim
	prim_b :: rec_b.data.prim.prim
	return (prim_a == .char && prim_b == .u8) || (prim_a == .u8 && prim_b == .char)
}

pub fn (g &Gen) is_addressable_arg(arg ast.ExprId) bool {
	ts := g.types_reg
	e :: g.a.expr(arg)
	match e.kind {
		.ident {
			return true
		}
		.group {
			return g.is_addressable_arg(e.data.group.left)
		}
		.prefix {
			return e.data.prefix.operator.kind == .star
		}
		.member {
			return g.is_addressable_arg(e.data.ident.left) || ts.is_ref(g.infer(e.data.ident.left))
		}
		.index {
			left_t := g.infer(e.data.index.left)
			return g.is_addressable_arg(e.data.index.left) || ts.is_ref(left_t) || ts.kind_of(ts.unwrap_alias(g.resolve_type(left_t))) == .array
		}
		else {
			return false
		}
	}
}

fn (g &Gen) foreign_symbol(ident string, scope_id string) ?string {
	key := g.resolve_fn_key(ident, scope_id) or { return none }
	fe :: g.find_fn_data(key) or { return none }
	if fe.foreign_lib == '' {
		return none
	}
	return if fe.foreign_symbol != '' { fe.foreign_symbol } else { fe.value }
}

pub fn (g &Gen) method_value_key(id ast.ExprId) ?string {
	access := g.facts.access_table.access_of(g.a.scope_id, id) or { return none }
	if access.kind == .method && g.fn_keys[access.method_scope_id] {
		return access.method_scope_id
	}
	return none
}

pub fn (g &Gen) member_call_key(id ast.ExprId, e &ast.Expr) ?string {
	if access := g.facts.access_table.access_of(g.a.scope_id, id) {
		if access.method_scope_id != '' && g.fn_keys[access.method_scope_id] {
			return access.method_scope_id
		}
	}
	// Method on a typed receiver.
	left_t := g.infer(e.data.ident.left)
	if key := g.method_key_for(left_t, e.data.ident.value) {
		return key
	}
	if key := g.method_key_for(g.types_reg.unwrap_alias(left_t), e.data.ident.value) {
		return key
	}
	// Module level function: `mod.fn(...)`.
	left := g.a.expr(e.data.ident.left)
	if left.kind == .ident {
		if module_scope := g.module_scope_id(left) {
			mod_cand := '${module_scope}.${e.data.ident.value}'@(g.allocator)
			if g.fn_keys[mod_cand] {
				return mod_cand
			}
		}
	}
	return none
}

pub fn (g &Gen) method_key_for(t types.TypeId, method string) ?string {
	ts := g.types_reg
	tsi :: g.type_scope_ident(t) or { return none }
	type_scope :: tsi.scope
	type_ident := tsi.ident
	scoped := '${type_scope}.${type_ident}.${method}'@(g.allocator)
	if g.fn_keys[scoped] {
		return scoped
	}
	g.allocator.free(scoped.str)
	if key := g.method_key(type_ident, method) {
		return key
	}
	// `alias A = T` inherits `T`s methods
	target := g.resolve_type(ts.unwrap_alias(g.resolve_type(t)))
	if ts.bare_ident(target) != ts.bare_ident(t) {
		if target_tsi := g.type_scope_ident(target) {
			if key := g.method_key(target_tsi.ident, method) {
				return key
			}
		}
	}
	base :: ts.get(ts.with_refs(t, 0))
	if base.kind == .array {
		return g.method_key(w.c_builtin_array_ident, method)
	}
	if base.kind == .map_type {
		return g.method_key(w.c_builtin_map_ident, method)
	}
	return none
}

fn (g &Gen) method_key(type_ident string, method string) ?string {
	exact := '${w.c_global_ident}.${type_ident}.${method}'@(g.allocator)
	if g.fn_keys[exact] {
		return exact
	}
	if !g.suffix_ready {
		panic('(${@code.file}:${@code.line}) method_key called before `fn_keys` is complete')
	}
	suffix :: '.${type_ident}.${method}'
	key :: g.suffix_keys[suffix]
	context.@allocator.free(suffix.str)
	if key.len == 0 {
		return none
	}
	return key
}

fn (g &Gen) index_suffix_keys() {
	for k, _ in g.fn_keys {
		for i := 0; i < int(k.len); i = i + 1 {
			if k.str[i] == `.` {
				suffix :: w.str_view(k, i, int(k.len))
				if suffix !in g.suffix_keys {
					g.suffix_keys[suffix] = k
				}
			}
		}
	}
	g.suffix_ready = true
}

struct TypeScopeIdentRetRes {
	scope string
	ident string
}

fn (g &Gen) type_scope_ident(t types.TypeId) ?TypeScopeIdentRetRes {
	ts := g.types_reg
	base := ts.with_refs(t, 0)
	brec :: ts.get(base)
	if ts.is_ref(t) && (brec.kind == .primitive || brec.kind == .void_type) {
		return TypeScopeIdentRetRes{
			scope: w.c_global_ident
			ident: ts.method_receiver_ident(t)
		}
	}
	match brec.kind {
		.primitive {
			return TypeScopeIdentRetRes{
				scope: w.c_global_ident
				ident: ts.bare_ident(base)
			}
		}
		.string_type {
			return TypeScopeIdentRetRes{
				scope: w.c_global_ident
				ident: w.c_builtin_string_ident
			}
		}
		.array {
			return TypeScopeIdentRetRes{
				scope: w.c_global_ident
				ident: ts.bare_ident(base)
			}
		}
		.map_type {
			return TypeScopeIdentRetRes{
				scope: w.c_global_ident
				ident: ts.bare_ident(base)
			}
		}
		.rune_type {
			return TypeScopeIdentRetRes{
				scope: w.c_global_ident
				ident: w.c_builtin_rune_ident
			}
		}
		.struct_type, .union_type {
			return TypeScopeIdentRetRes{
				scope: brec.data.st.scope_id
				ident: brec.data.st.ident
			}
		}
		.enum_type {
			return TypeScopeIdentRetRes{
				scope: brec.data.en.scope_id
				ident: brec.data.en.ident
			}
		}
		.fixed_array {
			return TypeScopeIdentRetRes{
				scope: w.c_global_ident
				ident: ts.bare_ident(base)
			}
		}
		.alias_type {
			return TypeScopeIdentRetRes{
				scope: g.find_type_scope(brec.data.al.ident)
				ident: brec.data.al.ident
			}
		}
		else {
			return none
		}
	}
}

fn (g &Gen) find_type_scope(ident string) string {
	if scope_id := g.type_scopes[ident] {
		return scope_id
	}
	return w.c_global_ident
}

// find_fn_data returns the data of fn `key`, from the AST that declared it.
pub fn (g &Gen) find_fn_data(key string) ?&ast.FnExprData {
	if fd := g.fn_defs[key] {
		a := g.all_asts[fd.ai]
		return a.fn_data(a.expr(fd.fe))
	}
	return none
}

fn (g &Gen) gen_print(b strings.Builder, st ast.Stmt) {
	ts := g.types_reg
	s :: st.data.print
	stream :: if s.print_kind == .eprint || s.print_kind == .eprintln { 'stderr' } else { 'stdout' }
	newline :: s.print_kind == .println || s.print_kind == .eprintln
	t := ts.unwrap_alias(g.infer(s.expr))
	val :: g.gen_expr(s.expr)
	nl :: if newline { 'fputc(\'\\n\', ${stream});'@(g.allocator) } else { '' }
	base := ts.get(ts.with_refs(t, 0))
	if !ts.is_ref(t) && base.kind == .string_type {
		tmp_name :: g.new_tmp()
		g.line(b, '{ w_string ${tmp_name} = ${val}; fwrite(${tmp_name}.str, 1, ${tmp_name}.len, ${stream}); ${nl} }')
		return
	}
	if ts.is_ref(t) {
		g.line(b, 'fprintf(${stream}, "%p", (void*)(${val})); ${nl}')
		return
	}
	if base.kind == .primitive {
		p := base.data.prim.prim
		fmt :: print_fmt(p)
		cast :: print_cast(p)
		if p == .bool || p == .untyped_bool {
			g.line(b, 'fprintf(${stream}, "%s", (${val}) ? "true" : "false"); ${nl}')
			return
		}
		g.line(b, 'fprintf(${stream}, "${fmt}", ${cast}(${val})); ${nl}')
		return
	}
	g.line(b, '/* TODO print type ${ts.ident(t)} */ ${nl}')
}

fn print_fmt(t types.Prim) string {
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

fn print_cast(t types.Prim) string {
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
