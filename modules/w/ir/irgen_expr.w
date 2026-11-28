// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w
$import w.ast
$import w.token
$import w.types

fn (g &IRGen) expr(id ast.ExprId) Val {
	if id == ast.c_nothing {
		return Val{}
	}
	e := g.a().expr(id)
	match e.kind {
		.basic_lit {
			return g.basic_lit(id, &e)
		}
		.nil_lit {
			return Val{
				reg: g.f.iconst(0)
				tid: g.ts.with_refs(g.ts.tid_void(), 1)
			}
		}
		.ident {
			return g.ident(id, &e)
		}
		.context_expr {
			return Val{
				reg:     g.ctx()
				tid:     g.context_tid
				is_addr: true
			}
		}
		.group {
			return g.expr(e.data.group.left)
		}
		.infix {
			return g.infix(id, &e)
		}
		.prefix {
			return g.prefix(id, &e)
		}
		.assign {
			g.assign(&e)
			return Val{}
		}
		.cast_expr {
			return g.cast(&e)
		}
		.call {
			return g.call_expr(id, &e)
		}
		.member {
			return g.member(id, &e)
		}
		.index {
			return g.index(id, &e)
		}
		.struct_init {
			return g.struct_init(id, &e)
		}
		.if_expr {
			return g.if_value(id, &e, 0)
		}
		.array_init {
			return g.fixed_array_init(&e)
		}
		.fn_expr {
			return g.fn_value(id, &e)
		}
		.comptime_expr {
			if e.data.ct.ct_ident == .sizeof && e.data.ct.poly_args.len == 1 {
				return Val{
					reg: g.f.iconst(g.size_of(e.data.ct.poly_args[0]))
					tid: g.ts.add_primitive(.int)
				}
			}
			g.error('jit: unexpected compile time expression `\$${ast.ct_ident_name(e.data.ct.ct_ident)}`'@(g.al))
			return Val{}
		}
		else {
			g.error('jit: unsupported expression `${ast.expr_type_name(e.kind)}`'@(g.al))
			return Val{}
		}
	}
}

// expr_as returns the value of `id` for a target of type `target`. For a reference target, it returns the address of a value `array`/`map`.
// See also: `cgen.Gen.gen_expr_as`.
fn (g &IRGen) expr_as(id ast.ExprId, target types.TypeId) Val {
	if target > 0 {
		tt := g.base(target)
		vt := g.base(g.resolver.infer(id))
		if g.ts.get(tt).refs == 1 && g.ts.get(vt).refs == 0 {
			kind := g.ts.kind_of(vt)
			if (kind == .array || kind == .map_type) && g.ts.kind_of(g.ts.with_refs(tt, 0)) == kind {
				return g.coerce_arg(id, target)
			}
		}
		if g.a().expr_kind(id) == .if_expr {
			e := g.a().expr(id)
			return g.if_value(id, &e, target)
		}
	}
	return g.expr(id)
}

// normalize sign or zero extends the integer `reg` to the width of type `t`.
fn (g &IRGen) normalize(reg int, t types.TypeId) int {
	info := g.scalar(t)
	if info.class != .gp || info.size >= 8 {
		return reg
	}
	r := g.f.new_reg(.gp)
	g.f.emit(Inst{
		op:  if info.signed { .sext } else { .zext }
		dst: r
		a:   reg
		aux: info.size
	})
	return r
}

fn (g &IRGen) is_unknown_prim(t types.TypeId) bool {
	rec := g.ts.get(g.base(t))
	return rec.kind == .primitive && rec.data.prim.prim == .unknown
}

fn (g &IRGen) is_bool(t types.TypeId) bool {
	rt := g.base(t)
	if g.ts.is_ref(rt) {
		return false
	}
	rec := g.ts.get(rt)
	return rec.kind == .primitive && (rec.data.prim.prim == .bool || rec.data.prim.prim == .untyped_bool)
}

fn (g &IRGen) convert(v Val, t types.TypeId) Val {
	if v.reg < 0 || v.is_addr || g.is_aggregate(t) || t <= 0 {
		return Val{
			reg:     v.reg
			tid:     if t > 0 { t } else { v.tid }
			is_addr: v.is_addr
		}
	}
	from := g.scalar(v.tid)
	to := g.scalar(t)
	from_class := g.f.classes[v.reg]
	f := g.f
	if from_class == .gp && to.class == .gp {
		if g.is_bool(t) && !g.is_bool(v.tid) {
			return Val{
				reg: f.setcc(.ne, v.reg, f.iconst(0))
				tid: t
			}
		}
		if to.size == 8 || (to.size > from.size && (!from.signed || to.signed))
			|| (to.size == from.size && to.signed == from.signed) {
			return Val{
				reg: v.reg
				tid: t
			}
		}
		return Val{
			reg: g.normalize(v.reg, t)
			tid: t
		}
	}
	if from_class == .gp {
		r := f.new_reg(to.class)
		f.emit(Inst{
			op:  if !from.signed && from.size == 8 { .u2f } else { .i2f }
			dst: r
			a:   v.reg
		})
		return Val{
			reg: r
			tid: t
		}
	}
	if to.class == .gp {
		r := f.new_reg(.gp)
		f.emit(Inst{
			op:  if !to.signed && to.size == 8 { .f2u } else { .f2i }
			dst: r
			a:   v.reg
		})
		return Val{
			reg: g.normalize(r, t)
			tid: t
		}
	}
	if from_class == to.class {
		return Val{
			reg: v.reg
			tid: t
		}
	}
	r := f.new_reg(to.class)
	f.emit(Inst{
		op:  .f2f
		dst: r
		a:   v.reg
	})
	return Val{
		reg: r
		tid: t
	}
}

// temp returns the address of a new frame slot for a value of type `t`.
fn (g &IRGen) temp(t types.TypeId) int {
	return g.f.slot_addr(g.f.new_slot(g.size_of(t), g.align_of(t)))
}

// materialize returns the address of the value `v`.
fn (g &IRGen) materialize(v Val) int {
	if v.is_addr {
		return v.reg
	}
	p := g.temp(v.tid)
	g.store_val(p, 0, v, v.tid)
	return p
}

fn (g &IRGen) copy_of(v Val) Val {
	if !v.is_addr {
		return v
	}
	p := g.temp(v.tid)
	g.f.memcpy(p, v.reg, g.size_of(v.tid))
	return Val{
		reg:     p
		tid:     v.tid
		is_addr: true
	}
}

//
// literals
//

fn (g &IRGen) float_const(v f64, t types.TypeId) Val {
	class := g.scalar(t).class
	bits := if class == .f32 {
		fv := f32(v)
		u64(*&u32(&fv))
	} else {
		*&u64(&v)
	}
	r := g.f.new_reg(if class == .gp { .f64 } else { class })
	g.f.emit(Inst{
		op:  .fconst
		dst: r
		imm: i64(bits)
	})
	return Val{
		reg: r
		tid: t
	}
}

fn (g &IRGen) basic_lit(id ast.ExprId, e &ast.Expr) Val {
	lit := e.data.lit
	t := g.resolver.infer(id)
	match lit.lit_kind {
		.integer {
			v := lit.value.replace('_', '', g.al)
			parsed := w.parse_integer_literal(v, g.al) or {
				g.error('jit: bad integer literal `${lit.value}`'@(g.al))
				return Val{}
			}
			bits := if parsed.negative { parsed.signed } else { i64(parsed.magnitude) }
			if g.is_float(t) {
				return g.float_const(f64(bits), t)
			}
			return Val{
				reg: g.f.iconst(bits)
				tid: t
			}
		}
		.float {
			v := lit.value.replace('_', '', g.al).f64()
			ft := if g.is_float(t) { t } else { g.ts.add_primitive(.f64) }
			return g.float_const(v, ft)
		}
		.bool {
			return Val{
				reg: g.f.iconst(if lit.value == 'true' { 1 } else { 0 })
				tid: g.ts.add_primitive(.bool)
			}
		}
		.rune {
			return Val{
				reg: g.f.iconst(i64(rune_literal_value(lit.value)))
				tid: if g.ts.is_unknown(t) { g.ts.tid_rune() } else { t }
			}
		}
		.string {
			return g.string_const(lit.value)
		}
		.cstring {
			r := g.f.new_reg(.gp)
			g.f.emit(Inst{
				op:  .data_addr
				dst: r
				imm: g.string_data_offset(lit.value)
			})
			return Val{
				reg: r
				tid: g.ts.with_refs(g.ts.add_primitive(.char), 1)
			}
		}
	}
}

fn (g &IRGen) string_const(s string) Val {
	st := g.ts.tid_string()
	p := g.temp(st)
	data := g.f.new_reg(.gp)
	g.f.emit(Inst{
		op:  .data_addr
		dst: data
		imm: g.string_data_offset(s)
	})
	str_f := g.field(st, 'str') or { FieldRef{} }
	len_f := g.field(st, 'len') or {
		FieldRef{
			off: 8
		}
	}
	g.f.store(p, str_f.off, data, g.ptr_size())
	g.f.store(p, len_f.off, g.f.iconst(i64(s.len)), 4)
	return Val{
		reg:     p
		tid:     st
		is_addr: true
	}
}

fn rune_literal_value(s string) u32 {
	bytes := []u8{cap: int(s.len)}
	i := 0
	for i < int(s.len) {
		c := s.at(i)
		if c == `\\` && i + 1 < int(s.len) {
			n := s.at(i + 1)
			bytes << match n {
				`n` { u8(`\n`) }
				`t` { u8(`\t`) }
				`r` { u8(`\r`) }
				`0` { u8(0) }
				else { n }
			}
			i += 2
			continue
		}
		bytes << c
		i++
	}
	defer {
		bytes.free()
	}
	if bytes.len == 0 {
		return 0
	}
	b0 := bytes[0]
	if b0 < 0x80 || bytes.len == 1 {
		return u32(b0)
	}
	if b0 & 0xe0 == 0xc0 && bytes.len >= 2 {
		return (u32(b0 & 0x1f) << 6) | u32(bytes[1] & 0x3f)
	}
	if b0 & 0xf0 == 0xe0 && bytes.len >= 3 {
		return (u32(b0 & 0x0f) << 12) | (u32(bytes[1] & 0x3f) << 6) | u32(bytes[2] & 0x3f)
	}
	if bytes.len >= 4 {
		return (u32(b0 & 0x07) << 18) | (u32(bytes[1] & 0x3f) << 12) | (u32(bytes[2] & 0x3f) << 6) | u32(bytes[3] & 0x3f)
	}
	return u32(b0)
}

//
// identifiers
//

fn (g &IRGen) local_addr(loc Local) int {
	if loc.env_off >= 0 {
		env := g.f.load(.gp, g.f.slot_addr(g.f.env_slot), 0, g.ptr_size(), false)
		addr := if loc.env_off == 0 { env } else { g.f.binop(.add, env, g.f.iconst(loc.env_off)) }
		if loc.by_ref {
			return g.f.load(.gp, addr, 0, g.ptr_size(), false)
		}
		return addr
	}
	p := g.f.slot_addr(loc.slot)
	if loc.by_ref {
		return g.f.load(.gp, p, 0, g.ptr_size(), false)
	}
	return p
}

fn (g &IRGen) ident(id ast.ExprId, e &ast.Expr) Val {
	value := e.data.ident.value
	if value == 'nil' {
		return Val{
			reg: g.f.iconst(0)
			tid: g.ts.with_refs(g.ts.tid_void(), 1)
		}
	}
	if addr := g.ident_addr(e) {
		t := g.ident_type(id, e)
		return g.load_val(addr, 0, t)
	}
	if value !in g.resolver.local_types {
		if key := g.resolver.resolve_fn_key(value, e.data.ident.scope_id) {
			return g.fn_addr_val(key, g.resolver.infer(id))
		}
	}
	g.error('jit: unknown identifier `${value}` in `${g.resolver.cur_scope}`'@(g.al))
	return Val{
		reg: g.f.iconst(0)
		tid: g.ts.add_primitive(.int)
	}
}

fn (g &IRGen) ident_type(id ast.ExprId, e &ast.Expr) types.TypeId {
	if loc := g.lookup(e.data.ident.value) {
		return loc.tid
	}
	return g.resolver.infer(id)
}

fn (g &IRGen) fn_addr_val(key string, t types.TypeId) Val {
	idx := g.fn_entry(key)
	r := g.f.new_reg(.gp)
	if idx >= 0 && g.fns[idx].is_extern {
		g.f.emit(Inst{
			op:  .iconst
			dst: r
			imm: i64(g.fns[idx].addr)
		})
	} else {
		g.f.emit(Inst{
			op:  .fn_addr
			dst: r
			aux: idx
		})
	}
	return Val{
		reg: r
		tid: t
	}
}

fn (g &IRGen) ident_addr(e &ast.Expr) ?int {
	value := e.data.ident.value
	if fv := g.foreign_vars[value] {
		if fv.addr == 0 {
			g.report_missing(fv.sym)
		}
		if fv.is_getter {
			r := g.f.new_reg(.gp)
			g.f.call(Call{
				kind:     .extern
				addr:     fv.addr
				args:     []CallArg{}
				ret_kind: .gp
				ret_reg:  r
				is_c:     true
			})
			return r
		}
		r := g.f.new_reg(.gp)
		g.f.emit(Inst{
			op:  .iconst
			dst: r
			imm: i64(fv.addr)
		})
		return r
	}
	if loc := g.lookup(value) {
		return g.local_addr(loc)
	}
	if name := g.resolver.global_c_name(value, e.data.ident.scope_id) {
		return g.global_addr(name)
	}
	return none
}

fn (g &IRGen) global_addr(name string) int {
	t := g.resolver.global_types[name] or { g.global_types[name] or { g.ts.add_primitive(.int) } }
	off := g.global_offset(name, t)
	r := g.f.new_reg(.gp)
	g.f.emit(Inst{
		op:  .global_addr
		dst: r
		imm: off
	})
	return r
}

//
// addresses
//

// addr_of returns the address of the value of `id`.
fn (g &IRGen) addr_of(id ast.ExprId) Val {
	e := g.a().expr(id)
	t := g.resolver.infer(id)
	match e.kind {
		.ident {
			if addr := g.ident_addr(&e) {
				return Val{
					reg:     addr
					tid:     g.ident_type(id, &e)
					is_addr: true
				}
			}
		}
		.group {
			return g.addr_of(e.data.group.left)
		}
		.member {
			if addr := g.member_addr(&e) {
				return Val{
					reg:     addr.reg
					tid:     addr.tid
					is_addr: true
				}
			}
		}
		.index {
			if addr := g.index_addr(&e) {
				return Val{
					reg:     addr.reg
					tid:     addr.tid
					is_addr: true
				}
			}
		}
		.prefix {
			if e.data.prefix.operator.kind == .star {
				p := g.expr(e.data.prefix.right)
				return Val{
					reg:     p.reg
					tid:     g.ts.unref(g.resolver.infer(e.data.prefix.right))
					is_addr: true
				}
			}
		}
		.context_expr {
			return Val{
				reg:     g.ctx()
				tid:     g.context_tid
				is_addr: true
			}
		}
		else {}
	}
	v := g.expr(id)
	return Val{
		reg:     g.materialize(v)
		tid:     if v.tid > 0 { v.tid } else { t }
		is_addr: true
	}
}

// base_addr returns the address of the struct `left` of type `left_t` that a member access uses.
// base_addr dereferences all references, except one.
fn (g &IRGen) base_addr(left ast.ExprId, left_t types.TypeId) int {
	refs := g.ts.refs(g.base(left_t))
	if refs == 0 {
		return g.addr_of(left).reg
	}
	p := g.expr(left).reg
	for _ in 0..refs - 1 {
		p = g.f.load(.gp, p, 0, g.ptr_size(), false)
	}
	return p
}

struct AddrVal {
	reg int
	tid types.TypeId
}

fn (g &IRGen) member_addr(e &ast.Expr) ?AddrVal {
	ident := e.data.ident.value
	left_t := g.resolver.infer(e.data.ident.left)
	base := g.ts.with_refs(g.base(left_t), 0)
	fr := g.field(base, ident) or { return none }
	p := g.base_addr(e.data.ident.left, left_t)
	addr := if fr.off == 0 { p } else { g.f.binop(.add, p, g.f.iconst(fr.off)) }
	return AddrVal{
		reg: addr
		tid: g.resolver.resolve_type(fr.tid)
	}
}

fn (g &IRGen) member(id ast.ExprId, e &ast.Expr) Val {
	ident := e.data.ident.value
	left := g.a().expr(e.data.ident.left)
	cat_t := g.a().expr_type(e.data.ident.left)
	is_value := cat_t > 0 && g.ts.kind_of(g.ts.unwrap_alias(cat_t)) != .enum_type
	if !is_value {
		if v := g.enum_member(e) {
			return v
		}
		if left.kind == .ident {
			if name := g.resolver.module_member(left, ident) {
				addr := g.global_addr(name)
				return g.load_val(addr, 0, g.resolver.infer(id))
			}
			if module_scope := g.resolver.module_scope_id(left) {
				key := '${module_scope}.${ident}'@(g.al)
				if g.resolver.fn_keys[key] {
					return g.fn_addr_val(key, g.resolver.infer(id))
				}
			}
		}
	}
	left_t := g.resolver.infer(e.data.ident.left)
	base := g.ts.with_refs(g.base(left_t), 0)
	brec := g.ts.get(base)
	if ident == 'len' && brec.kind == .fixed_array {
		return Val{
			reg: g.f.iconst(if brec.data.fa.len < 0 { 0 } else { brec.data.fa.len })
			tid: g.ts.add_primitive(.int)
		}
	}
	is_field := (brec.kind == .struct_type || brec.kind == .union_type) && g.ts.has_field(base, ident)
	if !is_field && brec.kind != .string_type && brec.kind != .array && brec.kind != .map_type {
		if key := g.resolver.method_key_for(left_t, ident) {
			return g.fn_addr_val(key, g.resolver.infer(id))
		}
		if key := g.resolver.method_key_for(g.ts.unwrap_alias(left_t), ident) {
			return g.fn_addr_val(key, g.resolver.infer(id))
		}
	}
	if addr := g.member_addr(e) {
		return g.load_val(addr.reg, 0, addr.tid)
	}
	g.error('jit: no field `${ident}` in `${g.ts.ident(base)}` (${brec.kind})'@(g.al))
	return Val{
		reg: g.f.iconst(0)
		tid: g.ts.add_primitive(.int)
	}
}

fn (g &IRGen) enum_member(e &ast.Expr) ?Val {
	left := g.a().expr(e.data.ident.left)
	field := e.data.ident.value
	t := if left.kind == .ident {
		g.facts.find_type(left.data.ident.value, if left.data.ident.scope_id != '' {
			left.data.ident.scope_id
		} else {
			g.resolver.cur_scope
		})
	} else if left.kind == .member {
		leftmost := g.a().expr(g.a().left_most(e.data.ident.left))
		if leftmost.kind != .ident {
			return none
		}
		scope := g.resolver.module_scope_id(leftmost) or { return none }
		g.facts.find_type(left.data.ident.value, scope)
	} else {
		types.TypeId(0)
	}
	if t <= 0 {
		return none
	}
	resolved := g.base(g.facts.resolve_type(t, if left.kind == .ident { left.data.ident.scope_id } else { '' }, alias: true))
	rec := g.ts.get(resolved)
	if rec.kind != .enum_type || rec.refs != 0 || !g.ts.has_field(resolved, field) {
		return none
	}
	return Val{
		reg: g.f.iconst(g.ts.enum_field_value(resolved, field))
		tid: resolved
	}
}

fn (g &IRGen) index_addr(e &ast.Expr) ?AddrVal {
	ts := g.ts
	left_t := g.resolver.infer(e.data.index.left)
	ult := g.base(left_t)
	base := ts.with_refs(ult, 0)
	brec := ts.get(base)
	if ts.is_voidptr(ts.unwrap_alias(left_t)) {
		p := g.expr(e.data.index.left).reg
		i := g.convert(g.expr(e.data.index.right), ts.add_primitive(.i64)).reg
		return AddrVal{
			reg: g.f.binop(.add, p, i)
			tid: ts.add_primitive(.u8)
		}
	}
	refs := ts.get(ult).refs
	if refs > 0 && !(refs == 1 && (brec.kind == .array || brec.kind == .fixed_array || brec.kind == .map_type)) {
		et := ts.unref(ult)
		p := g.expr(e.data.index.left).reg
		return AddrVal{
			reg: g.elem_addr(p, e.data.index.right, et)
			tid: et
		}
	}
	match brec.kind {
		.array {
			arr := if refs > 0 { g.expr(e.data.index.left).reg } else { g.addr_of(e.data.index.left).reg }
			et := g.resolver.resolve_type(brec.data.wrap.value_type)
			i := g.convert(g.expr(e.data.index.right), ts.add_primitive(.i64)).reg
			data_f := g.field(base, 'data') or { FieldRef{} }
			len_f := g.field(base, 'len') or {
				FieldRef{
					off: 8
				}
			}
			if g.bounds_checking() && !e.data.index.is_checked {
				n := g.f.load(.gp, arr, len_f.off, 4, true)
				bad_low := g.f.setcc(.lt, i, g.f.iconst(0))
				bad_high := g.f.setcc(.ge, i, n)
				ok := g.f.new_label()
				g.f.jz(g.f.binop(.or, bad_low, bad_high), ok)
				g.panic_index(i, n)
				g.f.label(ok)
			}
			data := g.f.load(.gp, arr, data_f.off, g.ptr_size(), false)
			stride := g.stride_of(et)
			off := if stride == 1 { i } else { g.f.binop(.mul, i, g.f.iconst(stride)) }
			return AddrVal{
				reg: g.f.binop(.add, data, off)
				tid: et
			}
		}
		.fixed_array {
			p := if refs > 0 { g.expr(e.data.index.left).reg } else { g.addr_of(e.data.index.left).reg }
			et := g.resolver.resolve_type(brec.data.fa.value_type)
			return AddrVal{
				reg: g.elem_addr(p, e.data.index.right, et)
				tid: et
			}
		}
		.string_type {
			s := if refs > 0 { g.expr(e.data.index.left).reg } else { g.addr_of(e.data.index.left).reg }
			str_f := g.field(base, 'str') or { FieldRef{} }
			p := g.f.load(.gp, s, str_f.off, g.ptr_size(), false)
			return AddrVal{
				reg: g.elem_addr(p, e.data.index.right, ts.add_primitive(.u8))
				tid: ts.add_primitive(.u8)
			}
		}
		else {}
	}
	return none
}

fn (g &IRGen) elem_addr(p int, index ast.ExprId, et types.TypeId) int {
	i := g.convert(g.expr(index), g.ts.add_primitive(.i64)).reg
	stride := g.stride_of(et)
	off := if stride == 1 { i } else { g.f.binop(.mul, i, g.f.iconst(stride)) }
	return g.f.binop(.add, p, off)
}

fn (g &IRGen) index(id ast.ExprId, e &ast.Expr) Val {
	if addr := g.index_addr(e) {
		return g.load_val(addr.reg, 0, addr.tid)
	}
	g.error('jit: unsupported index of `${g.ts.ident(g.resolver.infer(e.data.index.left))}`'@(g.al))
	return Val{
		reg: g.f.iconst(0)
		tid: g.ts.add_primitive(.int)
	}
}

fn (g &IRGen) bounds_checking() bool {
	return !g.facts.env.has_define(w.c_no_bounds_checking_define)
}

//
// operators
//

fn (g &IRGen) infix(id ast.ExprId, e &ast.Expr) Val {
	kind := e.data.infix.operator.kind
	if kind == .and || kind == .or {
		return g.logical(e)
	}
	t := g.resolver.infer(id)
	lt := g.resolver.infer(e.data.infix.left)
	rt := g.resolver.infer(e.data.infix.right)
	left := g.expr(e.data.infix.left)
	right := g.expr(e.data.infix.right)
	return g.binary(kind, left, right, lt, rt, t)
}

fn is_compare(kind token.Kind) bool {
	return kind == .eq || kind == .ne || kind == .lt || kind == .le || kind == .gt || kind == .ge
}

fn (g &IRGen) binary(kind token.Kind, left Val, right Val, lt types.TypeId, rt types.TypeId, t types.TypeId) Val {
	ts := g.ts
	f := g.f
	bool_t := ts.add_primitive(.bool)
	if g.is_string(lt) && is_compare(kind) {
		return Val{
			reg: g.string_compare(kind, left.reg, right.reg)
			tid: bool_t
		}
	}
	if is_compare(kind) {
		if g.is_float(lt) || g.is_float(rt) {
			ct := if g.is_float(lt) && g.is_float(rt) {
				if g.scalar(lt).class == .f64 || g.scalar(rt).class == .f64 {
					ts.add_primitive(.f64)
				} else {
					lt
				}
			} else if g.is_float(lt) {
				lt
			} else {
				rt
			}
			a := g.convert(left, ct).reg
			b := g.convert(right, ct).reg
			return Val{
				reg: f.setcc(cmp_cond(kind, true), a, b)
				tid: bool_t
			}
		}
		li := g.scalar(lt)
		ri := g.scalar(rt)
		lu := !li.signed || ts.is_ref(g.base(lt))
		ru := !ri.signed || ts.is_ref(g.base(rt))
		if (lu && li.size == 8 && !ru) || (ru && ri.size == 8 && !lu) {
			return Val{
				reg: g.mixed_compare(kind, left.reg, right.reg, !lu)
				tid: bool_t
			}
		}
		return Val{
			reg: f.setcc(cmp_cond(kind, !(lu && ru)), left.reg, right.reg)
			tid: bool_t
		}
	}
	if ts.is_ref(g.base(lt)) && (kind == .plus || kind == .dash) {
		// pointer arithmetic is in bytes, like `(u8*)p + n` of the C backend
		if ts.is_ref(g.base(rt)) && kind == .dash {
			return Val{
				reg: f.binop(.sub, left.reg, right.reg)
				tid: t
			}
		}
		n := g.convert(right, ts.add_primitive(.i64)).reg
		return Val{
			reg: f.binop(if kind == .plus { .add } else { .sub }, left.reg, n)
			tid: lt
		}
	}
	rtype := if g.ts.is_unknown(t) || t <= 0 { lt } else { t }
	if !g.is_float(rtype) && kind != .left_shift && kind != .right_shift && kind != .unsigned_right_shift {
		lb := g.base(lt)
		rb := g.base(rt)
		if g.is_int_prim(lb) && g.is_int_prim(rb) {
			rtype = g.int_op_type(lb, rb)
		}
	}
	if g.is_float(rtype) {
		a := g.convert(left, rtype).reg
		b := g.convert(right, rtype).reg
		op := match kind {
			.plus { Op.fadd }
			.dash { .fsub }
			.star { .fmul }
			else { .fdiv }
		}
		return Val{
			reg: f.binop(op, a, b)
			tid: rtype
		}
	}
	if kind == .left_shift || kind == .right_shift || kind == .unsigned_right_shift {
		// shift has the type of its left operand
		if !ts.is_unknown(lt) && lt > 0 && !g.is_unknown_prim(lt) && !ts.is_untyped(lt) {
			rtype = lt
		}
	}
	info := g.scalar(rtype)
	if kind == .left_shift || kind == .right_shift || kind == .unsigned_right_shift {
		a := g.convert(left, rtype).reg
		n := right.reg
		if kind == .unsigned_right_shift {
			li := g.scalar(lt)
			z := f.new_reg(.gp)
			f.emit(Inst{
				op:  .zext
				dst: z
				a:   a
				aux: li.size
			})
			return Val{
				reg: g.normalize(f.binop(.shr, z, n), rtype)
				tid: rtype
			}
		}
		op := if kind == .left_shift { Op.shl } else if info.signed { .sar } else { .shr }
		return Val{
			reg: g.normalize(f.binop(op, a, n), rtype)
			tid: rtype
		}
	}
	a := g.convert(left, rtype).reg
	b := g.convert(right, rtype).reg
	op := match kind {
		.plus { Op.add }
		.dash { .sub }
		.star { .mul }
		.slash {
			if info.signed {
				.sdiv
			} else {
				.udiv
			}
		}
		.mod {
			if info.signed {
				.srem
			} else {
				.urem
			}
		}
		.amp { .and }
		.pipe { .or }
		.xor { .xor }
		else {
			g.error('jit: unsupported operator `${int(kind)}`'@(g.al))
			Op.add
		}
	}
	return Val{
		reg: g.normalize(f.binop(op, a, b), rtype)
		tid: rtype
	}
}

fn (g &IRGen) is_int_prim(t types.TypeId) bool {
	if g.ts.is_ref(t) {
		return false
	}
	rec := g.ts.get(t)
	return rec.kind == .primitive && rec.data.prim.prim.is_integer_kind()
}

// int_op_type returns the type of an integer operation on the types `lb` and `rb`, like the C backend.
fn (g &IRGen) int_op_type(lb types.TypeId, rb types.TypeId) types.TypeId {
	ts := g.ts
	cb := ts.combine_arithmetic_type(lb, rb)
	crec := ts.get(cb)
	if crec.kind == .primitive && crec.data.prim.prim in [4]types.Prim{.i8, .u8, .i16, .u16} {
		return cb
	}
	li := g.scalar(lb)
	ri := g.scalar(rb)
	size := if li.size > ri.size { li.size } else { ri.size }
	if size < 4 {
		size = 4
	}
	unsigned := (li.size == size && !li.signed) || (ri.size == size && !ri.signed)
	for t in [3]types.TypeId{cb, lb, rb} {
		info := g.scalar(t)
		if info.size == size && info.signed == !unsigned && !ts.get(t).data.prim.prim.is_untyped() {
			return t
		}
	}
	return ts.add_primitive(if size == 8 {
		if unsigned {
			.u64
		} else {
			.i64
		}
	} else {
		if unsigned {
			.u32
		} else {
			.int
		}
	})
}

fn cmp_cond(kind token.Kind, signed bool) Cond {
	return match kind {
		.eq { .eq }
		.ne { .ne }
		.lt {
			if signed {
				.lt
			} else {
				.ult
			}
		}
		.le {
			if signed {
				.le
			} else {
				.ule
			}
		}
		.gt {
			if signed {
				.gt
			} else {
				.ugt
			}
		}
		else {
			if signed {
				.ge
			} else {
				.uge
			}
		}
	}
}

// mixed_compare compares a signed and an unsigned 64 bit operand by their values.
// `left_signed` is `true` if `a` is the signed operand.
fn (g &IRGen) mixed_compare(kind token.Kind, a int, b int, left_signed bool) int {
	f := g.f
	s := if left_signed { a } else { b }
	neg := f.setcc(.lt, s, f.iconst(0))
	u := f.setcc(cmp_cond(kind, false), a, b)
	// negative signed operand is less than all unsigned values
	is_less := kind == .lt || kind == .le || kind == .ne
	is_greater := kind == .gt || kind == .ge || kind == .ne
	result_if_neg := if left_signed { is_less } else { is_greater }
	if result_if_neg {
		return f.binop(.or, neg, u)
	}
	not_neg := f.binop(.xor, neg, f.iconst(1))
	return f.binop(.and, not_neg, u)
}

fn (g &IRGen) string_compare(kind token.Kind, a int, b int) int {
	f := g.f
	st := g.ts.tid_string()
	str_f := g.field(st, 'str') or { FieldRef{} }
	len_f := g.field(st, 'len') or {
		FieldRef{
			off: 8
		}
	}
	al := f.load(.gp, a, len_f.off, 4, false)
	bl := f.load(.gp, b, len_f.off, 4, false)
	ap := f.load(.gp, a, str_f.off, g.ptr_size(), false)
	bp := f.load(.gp, b, str_f.off, g.ptr_size(), false)
	if kind == .eq || kind == .ne {
		res := f.new_reg(.gp)
		f.mov(res, f.iconst(0))
		done := f.new_label()
		f.jz(f.setcc(.eq, al, bl), done)
		f.mov(res, f.iconst(1))
		f.jz(al, done)
		r := g.extern_call('memcmp', [ap, bp, al], .gp)
		f.mov(res, f.setcc(.eq, g.normalize(r, g.ts.add_primitive(.i32)), f.iconst(0)))
		f.label(done)
		return if kind == .eq { res } else { f.binop(.xor, res, f.iconst(1)) }
	}

	n := f.new_reg(.gp)
	f.mov(n, al)
	shorter := f.new_label()
	f.jz(f.setcc(.ugt, al, bl), shorter)
	f.mov(n, bl)
	f.label(shorter)
	c := f.new_reg(.gp)
	f.mov(c, f.iconst(0))
	skip := f.new_label()
	f.jz(n, skip)
	f.mov(c, g.normalize(g.extern_call('memcmp', [ap, bp, n], .gp), g.ts.add_primitive(.i32)))
	f.label(skip)
	by_len := f.new_label()
	end := f.new_label()
	f.jz(c, by_len)
	f.mov(c, f.setcc(cmp_cond(kind, true), c, f.iconst(0)))
	f.jmp(end)
	f.label(by_len)
	f.mov(c, f.setcc(cmp_cond(kind, false), al, bl))
	f.label(end)
	return c
}

fn (g &IRGen) logical(e &ast.Expr) Val {
	f := g.f
	is_and := e.data.infix.operator.kind == .and
	res := f.new_reg(.gp)
	done := f.new_label()
	left := g.cond(e.data.infix.left)
	f.mov(res, left)
	if is_and {
		f.jz(left, done)
	} else {
		f.jnz(left, done)
	}
	right := g.cond(e.data.infix.right)
	f.mov(res, right)
	f.label(done)
	return Val{
		reg: res
		tid: g.ts.add_primitive(.bool)
	}
}

fn (g &IRGen) prefix(id ast.ExprId, e &ast.Expr) Val {
	ts := g.ts
	f := g.f
	op := e.data.prefix.operator
	right := g.a().expr(e.data.prefix.right)
	match op.kind {
		.dash {
			v := g.expr(e.data.prefix.right)
			t := g.resolver.infer(id)
			if g.is_float(v.tid) {
				return Val{
					reg: f.unop(.fneg, v.reg)
					tid: v.tid
				}
			}
			return Val{
				reg: g.normalize(f.unop(.neg, g.convert(v, t).reg), t)
				tid: t
			}
		}
		.not {
			c := g.cond(e.data.prefix.right)
			return Val{
				reg: f.setcc(.eq, c, f.iconst(0))
				tid: ts.add_primitive(.bool)
			}
		}
		.bit_not {
			v := g.expr(e.data.prefix.right)
			t := g.resolver.infer(id)
			return Val{
				reg: g.normalize(f.unop(.not, v.reg), t)
				tid: t
			}
		}
		.star {
			p := g.expr(e.data.prefix.right)
			return g.load_val(p.reg, 0, ts.unref(g.resolver.infer(e.data.prefix.right)))
		}
		.amp {
			if g.resolver.is_from_context(e.data.prefix.right) {
				g.owns_ctx = true
			}
			amp := g.resolver.amp_depth(e)
			if amp.depth % 2 == 0 && g.a().expr(amp.inner).kind == .ident {
				v := g.expr(amp.inner)
				t := v.tid
				for _ in 0..amp.depth / 2 {
					t = ts.unref(t)
					v = g.load_val(v.reg, 0, t)
				}
				return v
			}
			if right.kind == .struct_init {
				return g.heap_struct(id, e, &right)
			}
			a := g.addr_of(e.data.prefix.right)
			return Val{
				reg: a.reg
				tid: ts.ref_up(a.tid)
			}
		}
		else {
			g.error('jit: unsupported prefix operator `${op.lexeme}`'@(g.al))
			return Val{}
		}
	}
}

// heap_struct returns the address of a new `&T{...}` allocated via `context` or its `@allocator:`.
fn (g &IRGen) heap_struct(id ast.ExprId, e &ast.Expr, init &ast.Expr) Val {
	ts := g.ts
	t := g.resolver.infer(e.data.prefix.right)
	size := g.size_of(t)
	alloc_key := '${w.c_mem_scope_id}.${w.c_allocator_ident}.alloc'@(g.al)
	allocator := if kv := g.a().at_allocator_field(*init) {
		g.expr(kv.value)
	} else {
		ctx := g.ctx()
		fr := g.field(g.context_tid, w.c_allocator_field) or { FieldRef{} }
		g.load_val(ctx, fr.off, fr.tid)
	}
	p := g.call_key_vals(alloc_key, [allocator, Val{reg: g.f.iconst(size), tid: ts.add_primitive(.usize)}])
	enum_t := ts.unwrap_alias(t)
	if ts.kind_of(enum_t) == .enum_type && ts.get(enum_t).refs == 0 {
		rec := ts.get(enum_t)
		first := if rec.data.en.enum_fields.len > 0 { rec.data.en.enum_fields[0].value } else { i64(0) }
		g.f.store(p.reg, 0, g.f.iconst(first), g.size_of(t))
	} else {
		v := g.expr(e.data.prefix.right)
		g.store_val(p.reg, 0, v, t)
	}
	return Val{
		reg: p.reg
		tid: ts.ref_up(t)
	}
}

fn (g &IRGen) assign(e &ast.Expr) {
	left := g.a().expr(e.data.infix.left)
	if left.kind == .ident && left.data.ident.value == w.c_ignore_ident {
		g.expr(e.data.infix.right)
		return
	}
	if g.resolver.is_from_context(e.data.infix.left) {
		g.owns_ctx = true
	}
	t := g.resolver.infer(e.data.infix.left)
	kind := e.data.infix.operator.kind
	if kind == .assign {
		// code evaluates left target before right value...
		addr := g.addr_of(e.data.infix.left)
		v := g.expr_as(e.data.infix.right, t)
		g.store_val(addr.reg, 0, v, addr.tid)
		return
	}
	addr := g.addr_of(e.data.infix.left)
	cur := g.load_val(addr.reg, 0, addr.tid)
	right := g.expr(e.data.infix.right)
	op := match kind {
		.plus_assign { token.Kind.plus }
		.dash_assign { .dash }
		.star_assign { .star }
		.slash_assign { .slash }
		.mod_assign { .mod }
		.xor_assign { .xor }
		.or_assign { .pipe }
		.and_assign { .amp }
		.left_shift_assign { .left_shift }
		.right_shift_assign { .right_shift }
		.unsigned_right_shift_assign { .unsigned_right_shift }
		else {
			g.error('jit: unsupported assignment `${e.data.infix.operator.lexeme}`'@(g.al))
			token.Kind.plus
		}
	}
	v := g.binary(op, cur, right, addr.tid, g.resolver.infer(e.data.infix.right), addr.tid)
	g.store_val(addr.reg, 0, v, addr.tid)
}

fn (g &IRGen) cast(e &ast.Expr) Val {
	t := g.resolver.resolve_type(e.data.group.tid)
	inner := g.a().expr(e.data.group.left)
	if inner.kind == .ident && g.ts.is_ref(g.resolver.unalias_type(t))
		&& inner.data.ident.value !in g.resolver.local_types {
		if key := g.resolver.resolve_fn_key(inner.data.ident.value, inner.data.ident.scope_id) {
			return Val{
				reg: g.c_callback(key)
				tid: t
			}
		}
	}
	if inner.kind == .member && g.ts.is_ref(g.resolver.unalias_type(t)) {
		if key := g.resolver.method_value_key(e.data.group.left) {
			return Val{
				reg: g.c_callback(key)
				tid: t
			}
		}
	}
	v := g.expr(e.data.group.left)
	if v.is_addr || g.is_aggregate(t) {
		return Val{
			reg:     v.reg
			tid:     t
			is_addr: v.is_addr
		}
	}
	return g.convert(v, t)
}

fn (g &IRGen) struct_init(id ast.ExprId, e &ast.Expr) Val {
	ts := g.ts
	prim := types.prim_from_ident(e.data.struct_ini.value)
	if prim != .unknown && e.data.struct_ini.kvs.len == 0 {
		t := ts.add_primitive(prim)
		if g.is_float(t) {
			return g.float_const(0.0, t)
		}
		return Val{
			reg: g.f.iconst(0)
			tid: t
		}
	}
	t := ts.with_refs(g.base(g.resolver.infer(id)), 0)
	p := g.temp(t)
	g.f.memzero(p, g.size_of(t))
	for kv in e.data.struct_ini.kvs {
		key := g.a().expr(kv.key)
		fname := if key.kind == .ident { key.data.ident.value } else { '' }
		if fname.starts_with('@') && e.data.struct_ini.value != w.c_builtin_context_ident {
			continue
		}
		fr := g.field(t, fname) or {
			g.error('jit: no field `${fname}` in `${ts.ident(t)}`'@(g.al))
			continue
		}
		ft := g.resolver.resolve_type(fr.tid)
		v := g.expr_as(kv.value, ft)
		g.store_val(p, fr.off, v, ft)
	}
	return Val{
		reg:     p
		tid:     t
		is_addr: true
	}
}

fn (g &IRGen) fixed_array_init(e &ast.Expr) Val {
	fa := g.resolver.fixed_array_type(e)
	rec := g.ts.get(fa)
	n := if rec.data.fa.len < 0 { 0 } else { rec.data.fa.len }
	et := g.resolver.resolve_type(rec.data.fa.value_type)
	stride := g.stride_of(et)
	p := g.temp(fa)
	g.f.memzero(p, g.size_of(fa))
	fill := if e.data.array_ini.init_id != ast.c_nothing && e.data.array_ini.exprs.len < n {
		g.expr_as(e.data.array_ini.init_id, et)
	} else {
		Val{}
	}
	for i in 0..n {
		v := if i < e.data.array_ini.exprs.len { g.expr_as(e.data.array_ini.exprs[i], et) } else { fill }
		g.store_val(p, i * stride, v, et)
	}
	return Val{
		reg:     p
		tid:     fa
		is_addr: true
	}
}

//
// if
//

// if_value returns the value of the `if` expression `e`. `hint` is the type of its target, if known.
fn (g &IRGen) if_value(id ast.ExprId, e &ast.Expr, hint types.TypeId) Val {
	t := g.a().expr_type(id)
	if t <= 0 || g.ts.is_untyped(t) {
		t = g.resolver.infer_if_result(e)
	}
	t = g.resolver.resolve_type(t)
	if hint > 0 && (t <= 0 || g.ts.is_unknown(t) || g.ts.is_untyped(t) || g.is_unknown_prim(t)) {
		t = g.resolver.resolve_type(hint)
	}
	if g.ts.is_nil(t) {
		t = g.ts.with_refs(g.ts.tid_void(), 1)
	}
	p := g.temp(t)
	g.if_expr(e, Val{
		reg:     p
		tid:     t
		is_addr: true
	})
	return g.load_val(p, 0, t)
}

// if_expr generates the `if` `e`. If `dst` is set, it stores the last expression of the branches to `dst`.
fn (g &IRGen) if_expr(e &ast.Expr, dst Val) {
	if e.data.if.unwrap_ident != '' {
		g.if_unwrap(e, dst)
		return
	}
	f := g.f
	end := f.new_label()
	next := f.new_label()
	c := g.cond(e.data.if.cond)
	f.jz(c, next)
	g.branch_body(e.data.if.body, dst)
	f.jmp(end)
	is_enum_match := g.resolver.is_exhaustive_enum_match(e)
	for i, elif in e.data.if.elseif {
		f.label(next)
		next = f.new_label()
		g.push_scope()
		for sid in elif.prelude {
			g.stmt(sid)
		}
		if !(is_enum_match && i == e.data.if.elseif.len - 1 && elif.prelude.len == 0) {
			ec := g.cond(elif.cond)
			f.jz(ec, next)
		}
		g.branch_body(elif.body, dst)
		g.pop_scope()
		f.jmp(end)
	}
	f.label(next)
	if e.data.if.else_id != ast.c_nothing {
		g.branch_body(e.data.if.else_id, dst)
	}
	f.label(end)
}

// if_ref returns the register of the address of the value of the `if` expression `if_id` of type `t`.
fn (g &IRGen) if_ref(if_id ast.ExprId, t types.TypeId) int {
	e := g.a().expr(if_id)
	ref_t := g.ts.ref_up(t)
	p := g.temp(ref_t)
	g.if_expr(&e, Val{
		reg:         p
		tid:         t
		is_addr:     true
		stores_addr: true
	})
	return g.load_val(p, 0, ref_t).reg
}

// branch_ref returns the register of the address of `value` of type `t`, the value of a branch of `if_ref`.
fn (g &IRGen) branch_ref(value ast.ExprId, t types.TypeId) int {
	if_id := g.resolver.if_arg(value)
	if if_id != ast.c_nothing {
		return g.if_ref(if_id, t)
	}
	if g.resolver.is_addressable_arg(value) {
		return g.addr_of(value).reg
	}
	return g.materialize(g.expr_as(value, t))
}

// branch_body generates a branch block. If `dst` is set, it stores the last expression to `dst`.
fn (g &IRGen) branch_body(body_id ast.StmtId, dst Val) {
	g.push_scope()
	defer {
		g.pop_scope()
	}
	body := g.a().stmt(body_id)
	if dst.reg < 0 || body.kind != .block {
		g.stmt(body_id)
		return
	}
	for i, sid in body.data.block.body {
		last := i == body.data.block.body.len - 1
		st := g.a().stmt(sid)
		if last && st.kind == .expr_stmt && !g.resolver.is_call_to_no_return(st.data.es.expr) {
			if dst.stores_addr {
				ref_t := g.ts.ref_up(dst.tid)
				g.store_val(dst.reg, 0, Val{reg: g.branch_ref(st.data.es.expr, dst.tid), tid: ref_t}, ref_t)
			} else {
				v := g.expr_as(st.data.es.expr, dst.tid)
				g.store_val(dst.reg, 0, v, dst.tid)
			}
		} else {
			g.stmt(sid)
		}
	}
}

//
// fn values
//

fn (g &IRGen) fn_value(id ast.ExprId, e &ast.Expr) Val {
	fd := g.a().fn_data(*e)
	key := ast.fn_scope_id(g.ts, fd)
	t := ast.fn_expr_type(g.ts, fd)
	if fd.captures.len == 0 {
		return g.fn_addr_val(key, t)
	}
	return g.closure(key, fd, t)
}
