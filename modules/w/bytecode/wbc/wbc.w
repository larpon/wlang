// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.bytecode
$import w.bytecode.vm
$import w.types

// .wbc file format
// NOTE: This is NOT a stable format. It is currently a quick and dirty hack to be able to save and load W bytecode
// to/from raw bytes. The current usecase is to be able to ship self contained executables that boot a W VM and loads
// + executes the saved W bytecode

pub alias WByteCode = []u8

// new_wbytecode returns an empty `WByteCode` backed by `allocator` (V's `WByteCode.new()`).
pub fn new_wbytecode(allocator mem.Allocator) WByteCode {
	out :WByteCode: []u8{@allocator: allocator}
	return out
}

pub c_magic :u32: 0x57424300 // 'W' 'B' 'C' '\0'
pub c_version_major :u16: 0
pub c_version_minor :u16: 1

// Flag is the header flag bit set (V's `@[flag]` enum: `has_context` = 1).
// NOTE: a combined bit set is not a valid `Flag` cast in W, so the set travels as a `u32`.
pub enum Flag as u32 {
	has_context = 1
}

// flag_has returns `true` if `flag` is set in `flags`.
@[inline]
pub fn flag_has(flags u32, flag Flag) bool {
	return (flags & u32(flag)) != 0
}

pub c_tag_strt :u32: 0x53545254 // 'STRT'
pub c_tag_idnt :u32: 0x49444E54 // 'IDNT'
pub c_tag_libs :u32: 0x4C494253 // 'LIBS'
pub c_tag_type :u32: 0x54595045 // 'TYPE'
pub c_tag_ffis :u32: 0x46464953 // 'FFIS'
pub c_tag_rtty :u32: 0x52545459 // 'RTTY'
pub c_tag_fns_ :u32: 0x464E5320 // 'FNS '
pub c_tag_root :u32: 0x524F4F54 // 'ROOT'
pub c_tag_end_ :u32: 0x454E4420 // 'END '

// LEB128 / varint constants
c_varint_payload_bits :u32: 7
c_varint_payload_mask :u8: 0x7f
c_varint_cont_bit :u8: 0x80
c_varint_max_bytes :: 10

@[inline]
fn (buf WByteCode) u16_be(off int) u16 {
	return (u16(buf[off]) << 8) | u16(buf[off + 1])
}

@[inline]
fn (buf WByteCode) u32_be(off int) u32 {
	return (u32(buf[off]) << 24) | (u32(buf[off + 1]) << 16) | (u32(buf[off + 2]) << 8) | u32(buf[off + 3])
}

pub enum Type as u8 {
	nil         = 0x01
	bool        = 0x02
	void        = 0x03
	i8          = 0x10
	i16         = 0x11
	i32         = 0x12
	int         = 0x13
	i64         = 0x14
	isize       = 0x15
	u8          = 0x18
	u16         = 0x19
	u32         = 0x1A
	u64         = 0x1B
	usize       = 0x1F
	f32         = 0x20
	f64         = 0x21
	rune        = 0x22
	char        = 0x23
	string      = 0x30
	cstring     = 0x31
	array       = 0x40
	fixed_array = 0x41
	map         = 0x42
	struct      = 0x50
	union       = 0x51
	enum        = 0x52
	alias       = 0x53
	fn          = 0x60
	ffi_symbol  = 0x61
	ffi_lib     = 0x62
}

fn type_from_bc_value(v bytecode.Value, memory &vm.Memory) !Type {
	match v.type {
		.nil {
			return .nil
		}
		.bool {
			return .bool
		}
		.i8 {
			return .i8
		}
		.i16 {
			return .i16
		}
		.i32 {
			return .i32
		}
		.int {
			return .int
		}
		.i64 {
			return .i64
		}
		.isize {
			return .isize
		}
		.u8 {
			return .u8
		}
		.u16 {
			return .u16
		}
		.u32 {
			return .u32
		}
		.u64 {
			return .u64
		}
		.usize {
			return .usize
		}
		.f32 {
			return .f32
		}
		.f64 {
			return .f64
		}
		.rune {
			return .rune
		}
		.ffi_symbol {
			return .ffi_symbol
		}
		.fn {
			return .fn
		}
		.agg {
			if memory == nil {
				return error('(${@code.file}:${@code.line}) saving an aggregate constant requires `vm.Memory`'@error)
			}
			rt :: memory.rt_types.get(v.type_id)
			if rt.kind != .string {
				return error('(${@code.file}:${@code.line}) cannot serialize a "${rt.ident}" constant'@error)
			}
			return .string
		}
		.ptr {
			if memory == nil {
				return error('(${@code.file}:${@code.line}) saving a pointer constant requires `vm.Memory`'@error)
			}
			addr :: v.addr()
			if !(addr in memory.cstrings) {
				return error('(${@code.file}:${@code.line}) pointer constant 0x${addr:x} not registered as a cstring literal. Can not serialize unknown pointer constants'@error)
			}
			return .cstring
		}
		.closure {
			return error('(${@code.file}:${@code.line}) closures cannot be serialized as constants'@error)
		}
	}
	return error('(${@code.file}:${@code.line}) unreachable'@error)
}

fn (buf &WByteCode) encode_constant(ctx &SaveCtx, v bytecode.Value) ! {
	kind :: type_from_bc_value(v, ctx.mem)!
	buf.write_varint(u64(v.type_id))
	match kind {
		.nil {
			buf << u8(Type.nil)
		}
		.bool {
			buf << u8(Type.bool)
			buf << if v.as_bool() { u8(1) } else { u8(0) }
		}
		.i8 {
			buf << u8(Type.i8)
			buf.write_i8(v.as_i8())
		}
		.i16 {
			buf << u8(Type.i16)
			buf.write_i16(v.as_i16())
		}
		.i32 {
			buf << u8(Type.i32)
			buf.write_i32(v.as_i32())
		}
		.int {
			buf << u8(Type.int)
			buf.write_i64(i64(v.as_int()))
		}
		.i64 {
			buf << u8(Type.i64)
			buf.write_i64(v.as_i64())
		}
		.isize {
			buf << u8(Type.isize)
			buf.write_i64(i64(v.as_isize()))
		}
		.u8 {
			buf << u8(Type.u8)
			buf << v.as_u8()
		}
		.u16 {
			buf << u8(Type.u16)
			buf.write_u16(v.as_u16())
		}
		.u32 {
			buf << u8(Type.u32)
			buf.write_u32(v.as_u32())
		}
		.u64 {
			buf << u8(Type.u64)
			buf.write_u64(v.as_u64())
		}
		.usize {
			buf << u8(Type.usize)
			buf.write_u64(u64(v.as_usize()))
		}
		.f32 {
			// NOTE: V's `f32_to_bits`/`f64_to_bits` punning helpers are `reinterpret_to` on the port
			buf << u8(Type.f32)
			buf.write_u32(v.reinterpret_to(.u32).as_u32())
		}
		.f64 {
			buf << u8(Type.f64)
			buf.write_u64(v.reinterpret_to(.u64).as_u64())
		}
		.rune {
			buf << u8(Type.rune)
			buf.write_u32(u32(v.as_rune()))
		}
		.string {
			buf << u8(Type.string)
			str_idx := ctx.intern_str(ctx.mem.read_string(v.addr()))
			buf.write_varint(u64(str_idx))
		}
		.cstring {
			buf << u8(Type.cstring)
			addr :: v.addr()
			if !(addr in ctx.mem.cstrings) {
				return error('(${@code.file}:${@code.line}) cstring at 0x${addr:x} is gone'@error)
			}
			cstr := ctx.mem.cstrings[addr]
			str_idx := ctx.intern_str(cstr)
			buf.write_varint(u64(str_idx))
		}
		.ffi_symbol {
			buf << u8(Type.ffi_symbol)
			fidx := ctx.intern_ffi(v.as_ffi_symbol())
			buf.write_varint(u64(fidx))
		}
		.fn {
			buf << u8(Type.fn)
			fidx := ctx.intern_fn(v.as_fn())!
			buf.write_varint(u64(fidx))
		}
		.void, .char, .array, .fixed_array, .map, .struct, .union, .enum, .alias, .ffi_lib {
			// NOTE: these should match `decode_constant`
			return error('(${@code.file}:${@code.line}) unreachable: ${kind} is not a valid constant'@error)
		}
	}
}

// write_header writes the fixed 24 byte `.wbc` header.
// NOTE: `.wbc` has no `$sizeof` or `$offsetof` - they are computed on the host *loading* the bytecode (allowing bytecode to run on both 64 and 32 bit hosts).
fn (out &WByteCode) write_header(has_context bool) {
	out.write_u32(c_magic)
	out.write_u16(c_version_major)
	out.write_u16(c_version_minor)
	flags := u32(0)
	if has_context {
		flags = flags | u32(Flag.has_context)
	}
	out.write_u32(flags)
	for _ in 0..12 {
		out << u8(0)
	}
}

// read_header checks the 24 byte `.wbc` header `header` and returns its flags.
fn read_header(header WByteCode) !u32 {
	magic :: header.u32_be(0)
	if magic != c_magic {
		return error('(${@code.file}:${@code.line}) bad magic 0x${magic:x} (expected 0x${c_magic:x})'@error)
	}
	ver_major :: header.u16_be(4)
	if ver_major != c_version_major {
		return error('(${@code.file}:${@code.line}) major version ${ver_major} not supported (loader = ${c_version_major})'@error)
	}
	return header.u32_be(8)
}

// write_section writes a `tag` + length framed `payload`.
fn (out WByteCode) write_section(tag u32, payload WByteCode) {
	out.write_u32(tag)
	out.write_u32(u32(payload.len))
	out.append_bytes(payload)
}

fn (buf &WByteCode) append_bytes(bytes []u8) {
	buf.ensure_cap(buf.len + bytes.len)
	for b in bytes {
		buf << b
	}
}

fn (buf &WByteCode) append_string(s string) {
	buf.ensure_cap(buf.len + int(s.len))
	for i := 0; i < int(s.len); i++ {
		buf << s.at(i)
	}
}

fn (buf &WByteCode) encode_type(tid types.TypeId, ctx &SaveCtx) ! {
	ts := ctx.ts
	rec := ts.get(tid)
	buf << u8(rec.refs)
	match rec.kind {
		.nil_type {
			buf << u8(Type.nil)
		}
		.void_type {
			buf << u8(Type.void)
		}
		.string_type {
			buf << u8(Type.string)
		}
		.rune_type {
			buf << u8(Type.rune)
		}
		.primitive {
			kind := type_from_prim(rec.data.prim.prim) or {
				return error('(${@code.file}:${@code.line}) primitive conversion of ${rec.data.prim.prim.name()} failed: ${err.msg()}'@error)
			}
			buf << u8(kind)
		}
		.array {
			buf << u8(Type.array)
			buf.encode_type(rec.data.wrap.value_type, ctx)!
		}
		.fixed_array {
			buf << u8(Type.fixed_array)
			buf.write_varint(u64(rec.data.fa.len))
			buf.encode_type(rec.data.fa.value_type, ctx)!
		}
		.map_type {
			buf << u8(Type.map)
			buf.encode_type(rec.data.mp.key_type, ctx)!
			buf.encode_type(rec.data.mp.value_type, ctx)!
		}
		.struct_type {
			buf << u8(Type.struct)
			ident_idx := ctx.intern_idnt(rec.data.st.ident)
			buf.write_varint(u64(ident_idx))
			buf.write_varint(u64(ctx.intern_idnt(rec.data.st.scope_id)))
			buf << if rec.data.st.is_foreign { u8(1) } else { u8(0) }
			buf.write_varint(u64(rec.data.st.fields.len))
			for field in rec.data.st.fields {
				fidx := ctx.intern_idnt(field.ident)
				buf.write_varint(u64(fidx))
				buf.encode_type(field.tid, ctx)!
			}
		}
		.union_type {
			buf << u8(Type.union)
			ident_idx := ctx.intern_idnt(rec.data.st.ident)
			buf.write_varint(u64(ident_idx))
			buf.write_varint(u64(ctx.intern_idnt(rec.data.st.scope_id)))
			buf << if rec.data.st.is_foreign { u8(1) } else { u8(0) }
			buf.write_varint(u64(rec.data.st.fields.len))
			for field in rec.data.st.fields {
				fidx := ctx.intern_idnt(field.ident)
				buf.write_varint(u64(fidx))
				buf.encode_type(field.tid, ctx)!
			}
		}
		.enum_type {
			buf << u8(Type.enum)
			ident_idx := ctx.intern_idnt(rec.data.en.ident)
			buf.write_varint(u64(ident_idx))
			buf.write_varint(u64(ctx.intern_idnt(rec.data.en.scope_id)))
			buf.write_varint(u64(int(rec.data.en.as_prim)))
			buf.write_varint(u64(rec.data.en.enum_fields.len))
			for field in rec.data.en.enum_fields {
				fidx := ctx.intern_idnt(field.ident)
				buf.write_varint(u64(fidx))
				buf.write_i64(field.value)
			}
		}
		.alias_type {
			buf << u8(Type.alias)
			ident_idx := ctx.intern_idnt(rec.data.al.ident)
			buf.write_varint(u64(ident_idx))
			buf.encode_type(rec.data.al.value_type, ctx)!
		}
		.fn_type {
			buf << u8(Type.fn)
			buf.write_varint(u64(rec.data.fnt.params.len))
			for param in rec.data.fnt.params {
				pidx := ctx.intern_idnt(param.ident)
				buf.write_varint(u64(pidx))
				buf.encode_type(param.tid, ctx)!
			}
			if rec.data.fnt.return_type != types.c_tid_nothing {
				buf << u8(1)
				buf.encode_type(rec.data.fnt.return_type, ctx)!
			} else {
				buf << u8(0)
			}
			// NOTE: the port's `FnData` carries no foreign binding, the FFIS entry does
			buf << u8(0)
		}
		.ffi_lib {
			buf << u8(Type.ffi_lib)
			lib_idx := ctx.intern_lib(rec.data.ffi.ident, !rec.data.ffi.ffi_user)
			buf.write_varint(u64(lib_idx))
		}
		.option {
			buf.encode_type(rec.data.wrap.value_type, ctx)!
		}
		.result {
			buf.encode_type(rec.data.wrap.value_type, ctx)!
		}
		.err, .tref, .deferred, .poly_param, .poly_value {
			return error('(${@code.file}:${@code.line}) encode_type: unsupported type "${ts.ident(tid)}"'@error)
		}
	}
}

// Lib is one interned `$system_library`/`$library` binding (the V host interns `types.FFILib`).
struct Lib {
	lib       string
	is_system bool
}

// SaveCtx interns strings, identifiers, libraries, FFI symbols and fns while saving.
struct SaveCtx {
	mem        &vm.Memory = nil
	ts         &types.Types = nil

	strt_index #[string]int
	strt_order []string

	idnt_index #[string]int
	idnt_order []string

	lib_index  #[string]int // key = '<0 system / 1 user>|${lib_name}'
	lib_order  []Lib

	ffi_index  #[string]int // key = '${name}|${symbol}|${is_getter}|${lib_key}'
	ffi_order  []&bytecode.FFISymbol

	fn_index   #[u64]int
	fn_order   []&bytecode.Fn
	fns_blobs  []WByteCode
	root_idx   int = -1
	allocator  mem.Allocator
}

fn (ctx &SaveCtx) intern_str(s string) int {
	if s in ctx.strt_index {
		return ctx.strt_index[s]
	}
	i :: ctx.strt_order.len
	ctx.strt_index[s] = i
	ctx.strt_order << s
	return i
}

fn (ctx &SaveCtx) intern_idnt(s string) int {
	if s in ctx.idnt_index {
		return ctx.idnt_index[s]
	}
	i :: ctx.idnt_order.len
	ctx.idnt_index[s] = i
	ctx.idnt_order << s
	return i
}

fn (ctx &SaveCtx) intern_lib(lib string, is_system bool) int {
	t :: if is_system { 0 } else { 1 }
	key :: '${t}|${lib}'
	if key in ctx.lib_index {
		return ctx.lib_index[key]
	}
	ctx.intern_str(lib)
	i :: ctx.lib_order.len
	ctx.lib_index[key] = i
	ctx.lib_order << Lib{
		lib:       lib
		is_system: is_system
	}
	return i
}

fn (ctx &SaveCtx) intern_ffi(sym &bytecode.FFISymbol) int {
	t :: if sym.foreign.is_system { 0 } else { 1 }
	lib_key :: '${t}|${sym.foreign.lib}'
	key :: '${sym.name}|${sym.foreign.symbol}|${sym.foreign.is_getter}|${lib_key}|${ctx.ts.ident(sym.type)}'
	if key in ctx.ffi_index {
		return ctx.ffi_index[key]
	}
	i :: ctx.ffi_order.len
	ctx.ffi_index[key] = i
	ctx.ffi_order << sym
	return i
}

fn (ctx &SaveCtx) intern_fn(f &bytecode.Fn) !int {
	addr :: if f.chunk.code.len > 0 { u64(f.chunk.code.data) } else { u64(0) }
	if addr != 0 {
		if addr in ctx.fn_index {
			return ctx.fn_index[addr]
		}
	}
	for cv in f.chunk.constants {
		ctx.prewalk_value(cv)!
	}
	buf := new_wbytecode(ctx.allocator)
	buf.write_varint(u64(f.arity))
	buf.write_varint(u64(f.num_locals))
	buf.write_varint(if f.uses_context { u64(1) } else { u64(0) })
	buf.write_varint(u64(f.frame_slots.len))
	for slot in f.frame_slots {
		buf.write_varint(u64(slot.type_id))
		buf.write_varint(u64(slot.alt_type_id))
	}
	buf.write_varint(if f.has_sret { u64(1) } else { u64(0) })
	buf.write_varint(u64(f.context_slot))
	buf.write_varint(u64(f.param_copies.len))
	for pc in f.param_copies {
		buf.write_varint(u64(pc.slot))
		buf.write_varint(u64(pc.data_slot))
		buf.write_varint(u64(pc.type_id))
	}
	name_idx := ctx.intern_idnt(f.name)
	buf.write_varint(u64(name_idx))
	buf.write_varint(u64(f.chunk.code.len))
	buf.append_bytes(f.chunk.code)
	buf.write_varint(u64(f.chunk.constants.len))
	for cv in f.chunk.constants {
		buf.encode_constant(ctx, cv)!
	}
	ctx.fns_blobs << buf
	idx :: ctx.fns_blobs.len - 1
	if addr != 0 {
		ctx.fn_index[addr] = idx
	}
	return idx
}

fn (ctx &SaveCtx) prewalk_value(v bytecode.Value) ! {
	match v.type {
		.fn {
			ctx.intern_fn(v.as_fn())!
		}
		.agg {
			if ctx.mem.rt_types.get(v.type_id).kind == .string {
				ctx.intern_str(ctx.mem.read_string(v.addr()))
			}
		}
		.ffi_symbol {
			fs := v.as_ffi_symbol()
			ctx.intern_idnt(fs.name)
			ctx.intern_lib(fs.foreign.lib, fs.foreign.is_system)
			ctx.intern_str(fs.foreign.symbol)
			ctx.intern_ffi(fs)
			ctx.prewalk_type(fs.type)
		}
		.nil, .bool, .i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64, .rune, .closure, .ptr {
			// NOTE: please keep this exhaustive so adding a new `bytecode.ValueType` variant will get noticed
		}
	}
}

fn (ctx &SaveCtx) prewalk_type(tid types.TypeId) {
	ts := ctx.ts
	rec :: ts.get(tid)
	match rec.kind {
		.err, .tref, .deferred, .primitive, .nil_type, .void_type, .string_type, .rune_type, .poly_param, .poly_value {
			// NOTE: please keep this exhaustive so adding a new `types.TypeKind` variant will get noticed
		}
		.array {
			ctx.prewalk_type(rec.data.wrap.value_type)
		}
		.fixed_array {
			ctx.prewalk_type(rec.data.fa.value_type)
		}
		.map_type {
			ctx.prewalk_type(rec.data.mp.key_type)
			ctx.prewalk_type(rec.data.mp.value_type)
		}
		.struct_type {
			ctx.intern_idnt(rec.data.st.ident)
			ctx.intern_idnt(rec.data.st.scope_id)
			for field in rec.data.st.fields {
				ctx.intern_idnt(field.ident)
				ctx.prewalk_type(field.tid)
			}
		}
		.union_type {
			ctx.intern_idnt(rec.data.st.ident)
			ctx.intern_idnt(rec.data.st.scope_id)
			for field in rec.data.st.fields {
				ctx.intern_idnt(field.ident)
				ctx.prewalk_type(field.tid)
			}
		}
		.enum_type {
			ctx.intern_idnt(rec.data.en.ident)
			ctx.intern_idnt(rec.data.en.scope_id)
			for field in rec.data.en.enum_fields {
				ctx.intern_idnt(field.ident)
			}
		}
		.alias_type {
			ctx.intern_idnt(rec.data.al.ident)
			ctx.prewalk_type(rec.data.al.value_type)
		}
		.fn_type {
			for param in rec.data.fnt.params {
				ctx.intern_idnt(param.ident)
				ctx.prewalk_type(param.tid)
			}
			if rec.data.fnt.return_type != types.c_tid_nothing {
				ctx.prewalk_type(rec.data.fnt.return_type)
			}
			// NOTE: the port's `FnData` carries no foreign binding (see `encode_type`)
		}
		.ffi_lib {
			ctx.intern_lib(rec.data.ffi.ident, !rec.data.ffi.ffi_user)
		}
		.option {
			ctx.prewalk_type(rec.data.wrap.value_type)
		}
		.result {
			ctx.prewalk_type(rec.data.wrap.value_type)
		}
	}
}

// save saves a compiled program closure to `.wbc` bytes
pub fn save(closure bytecode.Closure, has_context bool, memory &vm.Memory, al mem.Allocator) !WByteCode {
	alloc :: __pick_allocator(al, context.@allocator)
	ctx := &SaveCtx{
		mem:        memory
		ts:         memory.rt_types.types_reg
		strt_index: #[string]int{@allocator: alloc}
		strt_order: []string{@allocator: alloc}
		idnt_index: #[string]int{@allocator: alloc}
		idnt_order: []string{@allocator: alloc}
		lib_index:  #[string]int{@allocator: alloc}
		lib_order:  []Lib{@allocator: alloc}
		ffi_index:  #[string]int{@allocator: alloc}
		ffi_order:  []&bytecode.FFISymbol{@allocator: alloc}
		fn_index:   #[u64]int{@allocator: alloc}
		fn_order:   []&bytecode.Fn{@allocator: alloc}
		fns_blobs:  []WByteCode{@allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
	fun := closure.fun
	ctx.root_idx = ctx.intern_fn(&fun)!

	// RTTY: runtime type table
	rtty := new_wbytecode(alloc)
	rtty.write_varint(u64(memory.rt_types.types.len))
	for i, rt in memory.rt_types.types {
		rtty << u8(rt.kind)
		rtty.write_varint(u64(ctx.intern_idnt(rt.ident)))
		rtty.write_varint(u64(ctx.intern_str(memory.rt_types.key_of(u16(i)))))
		rtty << u8(rt.prim)
		rtty.write_varint(u64(rt.elem))
		rtty.write_varint(u64(rt.len))
		rtty.write_varint(u64(rt.map_key))
		rtty.write_varint(u64(rt.decl_size))
		rtty.write_varint(u64(rt.decl_align))
		rtty.write_varint(u64(rt.fields.len))
		for f in rt.fields {
			rtty.write_varint(u64(ctx.intern_idnt(f.name)))
			rtty.write_varint(u64(f.type_id))
			if rt.kind == .enum {
				rtty.write_varint(u64(f.offset))
			}
		}
	}
	rtty.write_varint(u64(memory.global_slots.len))
	for slot in memory.global_slots {
		rtty.write_varint(u64(slot.type_id))
	}
	out := new_wbytecode(alloc)
	out.write_header(has_context)

	// STRT
	strt := new_wbytecode(alloc)
	strt.write_varint(u64(ctx.strt_order.len))
	for s in ctx.strt_order {
		strt.write_varint(u64(s.len))
		if int(s.len) > 0 {
			strt.append_string(s)
		}
	}
	out.write_section(c_tag_strt, strt)

	// IDNT
	idnt := new_wbytecode(alloc)
	idnt.write_varint(u64(ctx.idnt_order.len))
	for s in ctx.idnt_order {
		idnt.write_varint(u64(s.len))
		if int(s.len) > 0 {
			idnt.append_string(s)
		}
	}
	out.write_section(c_tag_idnt, idnt)

	out.write_section(c_tag_rtty, rtty)

	// LIBS (optional)
	if ctx.lib_order.len > 0 {
		libs := new_wbytecode(alloc)
		libs.write_varint(u64(ctx.lib_order.len))
		for lib in ctx.lib_order {
			t := if lib.is_system { 0 } else { 1 }
			libs.write_varint(u64(t))
			if !(lib.lib in ctx.strt_index) {
				return error('(${@code.file}:${@code.line}) LIBS: lib name "${lib.lib}" not interned in STRT (prewalk bug)'@error)
			}
			lib_idx := ctx.strt_index[lib.lib]
			libs.write_varint(u64(lib_idx))
		}
		out.write_section(c_tag_libs, libs)
	}

	// FFIS (optional)
	if ctx.ffi_order.len > 0 {
		ffis := new_wbytecode(alloc)
		ffis.write_varint(u64(ctx.ffi_order.len))
		for fs in ctx.ffi_order {
			name_idx := ctx.intern_idnt(fs.name)
			sym_idx := ctx.intern_str(fs.foreign.symbol)
			lib_idx := ctx.intern_lib(fs.foreign.lib, fs.foreign.is_system)
			ffis.write_varint(u64(name_idx))
			ffis.write_varint(u64(lib_idx))
			ffis.write_varint(u64(sym_idx))
			ffis << if fs.foreign.is_getter { u8(1) } else { u8(0) }
			ffis.encode_type(fs.type, ctx)!
		}
		out.write_section(c_tag_ffis, ffis)
	}

	// FNS
	fns := new_wbytecode(alloc)
	fns.write_varint(u64(ctx.fns_blobs.len))
	for blob in ctx.fns_blobs {
		fns.write_varint(u64(blob.len))
		fns.append_bytes(blob)
	}
	out.write_section(c_tag_fns_, fns)

	// ROOT
	root := new_wbytecode(alloc)
	root.write_varint(u64(ctx.root_idx))
	out.write_section(c_tag_root, root)

	// END
	out.write_section(c_tag_end_, new_wbytecode(alloc))

	return out
}

// LoadCtx carries the decoded pools while loading.
struct LoadCtx {
	mem       &vm.Memory = nil
	ts        &types.Types = nil
	strt      []string
	idnt      []string
	libs      []types.TypeId // ffi_lib TypeIds (the V host carries `types.FFILib` values)
	ffis      []bytecode.FFISymbol
	allocator mem.Allocator
}

pub struct LoadedProgram {
	closure     bytecode.Closure
	has_context bool
}

// load consumes a `.wbc` byte buffer into a runnable closure. `memory` must outlive the closure.
pub fn load(buf WByteCode, memory &vm.Memory, al mem.Allocator) !LoadedProgram {
	alloc :: __pick_allocator(al, context.@allocator)
	r := Reader{
		buf:       buf
		allocator: alloc
	}
	header :WByteCode= r.read_bytes(24)!
	flags :: read_header(header)!
	header.free()
	has_context :: flag_has(flags, .has_context)

	ctx := &LoadCtx{
		mem:        memory
		ts:         memory.rt_types.types_reg
		strt:       []string{@allocator: alloc}
		idnt:       []string{@allocator: alloc}
		libs:       []types.TypeId{@allocator: alloc}
		ffis:       []bytecode.FFISymbol{@allocator: alloc}
		allocator:  alloc
		@allocator: alloc
	}
	fns_payload := new_wbytecode(alloc)
	fns_count := -1
	root_idx := -1

	for {
		tag :: r.read_u32()!
		ln := r.read_u32()!
		section := r.read_bytes(int(ln))!
		if tag == c_tag_strt {
			ctx.strt = section.read_string_pool(alloc)!
		} else if tag == c_tag_idnt {
			ctx.idnt = section.read_string_pool(alloc)!
		} else if tag == c_tag_libs {
			ctx.libs = section.read_libs(ctx)!
		} else if tag == c_tag_ffis {
			ctx.ffis = section.read_ffis(ctx)!
		} else if tag == c_tag_rtty {
			section.read_rt_types(ctx)!
		} else if tag == c_tag_fns_ {
			fns_payload = section
			fr := Reader{
				buf:       fns_payload
				allocator: alloc
			}
			fns_count = int(fr.read_varint()!)
		} else if tag == c_tag_root {
			rr := Reader{
				buf:       section
				allocator: alloc
			}
			root_idx = int(rr.read_varint()!)
		} else if tag == c_tag_end_ {
			break
		} else {
			return error('(${@code.file}:${@code.line}) unknown tag "${tag}"'@error)
		}
	}

	if fns_count < 0 || root_idx < 0 {
		return error('(${@code.file}:${@code.line}) missing FNS/ROOT section'@error)
	}
	if root_idx >= fns_count {
		return error('(${@code.file}:${@code.line}) ROOT (${root_idx}) out of bounds (FNS count ${fns_count})'@error)
	}

	fns := []bytecode.Fn{cap: fns_count, @allocator: alloc}
	fr := Reader{
		buf:       fns_payload
		allocator: alloc
	}
	_ = fr.read_varint()! // re-read count for position
	for _ in 0..fns_count {
		blob_len := fr.read_varint()!
		blob := fr.read_bytes(int(blob_len))!
		fns << blob.decode_fn(ctx, fns)!
	}

	closure :: bytecode.Closure{
		fun: fns[root_idx]
	}
	return LoadedProgram{
		closure:     closure
		has_context: has_context
	}
}

fn (buf WByteCode) decode_fn(ctx &LoadCtx, parents []bytecode.Fn) !bytecode.Fn {
	r := Reader{
		buf:       buf
		allocator: ctx.allocator
	}
	arity :: int(r.read_varint()!)
	num_locals :: int(r.read_varint()!)
	uses_context :: r.read_varint()! != 0
	frame_slots_n := int(r.read_varint()!)
	frame_slots := []bytecode.DataSlot{cap: frame_slots_n, @allocator: ctx.allocator}
	for _ in 0..frame_slots_n {
		frame_slots << bytecode.DataSlot{
			type_id:     ctx.read_type_id(&r)!
			alt_type_id: ctx.read_type_id(&r)!
		}
	}
	has_sret :: r.read_varint()! != 0
	context_slot :: u32(r.read_varint()!)
	param_copies_n := int(r.read_varint()!)
	param_copies := []bytecode.ParamCopy{cap: param_copies_n, @allocator: ctx.allocator}
	for _ in 0..param_copies_n {
		param_copies << bytecode.ParamCopy{
			slot:      u16(r.read_varint()!)
			data_slot: u32(r.read_varint()!)
			type_id:   ctx.read_type_id(&r)!
		}
	}
	name_idx :: int(r.read_varint()!)
	if name_idx < 0 || name_idx >= ctx.idnt.len {
		return error('(${@code.file}:${@code.line}) fn name IDNT idx ${name_idx} out of bounds'@error)
	}
	name :: ctx.idnt[name_idx]
	code_len := int(r.read_varint()!)
	code :: r.read_bytes(code_len)!
	consts_n := int(r.read_varint()!)
	chunk := bytecode.Chunk{
		code:      code
		constants: []bytecode.Value{cap: consts_n, @allocator: ctx.allocator}
	}
	for _ in 0..consts_n {
		v :: decode_constant(&r, ctx, parents)!
		chunk.constants << v
	}
	fun := bytecode.Fn{
		arity:        arity
		chunk:        chunk
		name:         name
		num_locals:   num_locals
		uses_context: uses_context
		frame_slots:  frame_slots
		has_sret:     has_sret
		context_slot: context_slot
		param_copies: param_copies
	}
	ctx.check_code(&fun)!
	fun.compute_frame_layout(&ctx.mem.rt_types)
	return fun
}

// check_code checks all type ids, field indexes, data slots etc. in `fun` code exist.
fn (ctx &LoadCtx) check_code(fun &bytecode.Fn) ! {
	chunk :: fun.chunk
	rt_types :: ctx.mem.rt_types.types
	at := 0
	for at < chunk.code.len {
		if chunk.code[at] > u8(bytecode.OpCode.call_c_ptr) {
			return error('(${@code.file}:${@code.line}) unknown op code ${chunk.code[at]} at code offset ${at}'@error)
		}
		op :: bytecode.OpCode(chunk.code[at])
		size :: bytecode.instruction_size(op)
		if at + size > chunk.code.len {
			return error('(${@code.file}:${@code.line}) `.${op}` at code offset ${at} is truncated'@error)
		}
		match op {
			.field, .offset_of {
				type_id :: chunk.read_u16_from(at + 1)
				check_operand(op, at, type_id, rt_types.len)!
				check_operand(op, at, chunk.read_u16_from(at + 3), rt_types[type_id].fields.len)!
			}
			.elem, .size_of, .load, .store, .copy, .array_index {
				check_operand(op, at, chunk.read_u16_from(at + 1), rt_types.len)!
			}
			.frame_addr, .zero, .context_push, .context_pop {
				check_operand(op, at, chunk.read_u32_from(at + 1), fun.frame_slots.len)!
			}
			.global_addr {
				check_operand(op, at, chunk.read_u32_from(at + 1), ctx.mem.global_slots.len)!
			}
			.call, .call_ffi, .call_c_ptr {
				// the result slot is the last operand
				dest_slot :: chunk.read_u32_from(at + size - 4)
				if dest_slot != bytecode.c_no_frame_slot {
					check_operand(op, at, dest_slot, fun.frame_slots.len)!
				}
			}
			else {}
		}
		at += size
	}
}

// check_operand checks that operand `value` of `op` at code offset `at` is less than `count`.
fn check_operand(op bytecode.OpCode, at int, value u32, count int) ! {
	if u64(value) >= u64(count) {
		return error('(${@code.file}:${@code.line}) operand ${value} of `.${op}` at code offset ${at} is out of range 0..${count}'@error)
	}
}

fn (ctx &LoadCtx) read_type_id(r &Reader) !u16 {
	type_id :: r.read_varint()!
	if type_id >= u64(ctx.mem.rt_types.types.len) {
		return error('(${@code.file}:${@code.line}) runtime type id ${type_id} out of bounds'@error)
	}
	return u16(type_id)
}

fn decode_constant(r &Reader, ctx &LoadCtx, parents []bytecode.Fn) !bytecode.Value {
	type_id :: u16(r.read_varint()!)
	raw := r.read_u8()!
	wbc_type := Type(raw)
	value := decode_constant_value(r, ctx, parents, wbc_type, raw)!
	value.type_id = type_id
	return value
}

fn decode_constant_value(r &Reader, ctx &LoadCtx, parents []bytecode.Fn, wbc_type Type, raw u8) !bytecode.Value {
	match wbc_type {
		.nil {
			return bytecode.c_nil_value
		}
		.bool {
			return ctx.mem.make_value(r.read_u8()! != 0)
		}
		.i8 {
			return ctx.mem.make_value(i8(r.read_u8()!))
		}
		.i16 {
			return ctx.mem.make_value(i16(r.read_u16()!))
		}
		.i32 {
			return ctx.mem.make_value(i32(r.read_u32()!))
		}
		.int {
			return ctx.mem.make_value(int(i64_from_u64(r.read_u64()!)))
		}
		.i64 {
			return ctx.mem.make_value(i64_from_u64(r.read_u64()!))
		}
		.isize {
			return ctx.mem.make_value(isize(i64_from_u64(r.read_u64()!)))
		}
		.u8 {
			return ctx.mem.make_value(r.read_u8()!)
		}
		.u16 {
			return ctx.mem.make_value(r.read_u16()!)
		}
		.u32 {
			return ctx.mem.make_value(r.read_u32()!)
		}
		.u64 {
			return ctx.mem.make_value(r.read_u64()!)
		}
		.usize {
			return ctx.mem.make_value(usize(r.read_u64()!))
		}
		.f32 {
			// NOTE: V's `f32_from_bits`/`f64_from_bits` punning helpers are `reinterpret_to` on the port
			return ctx.mem.make_value(r.read_u32()!).reinterpret_to(.f32)
		}
		.f64 {
			return ctx.mem.make_value(r.read_u64()!).reinterpret_to(.f64)
		}
		.rune {
			return ctx.mem.make_value(rune(r.read_u32()!))
		}
		.string {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= ctx.strt.len {
				return error('(${@code.file}:${@code.line}) STRING idx ${idx} out of bounds'@error)
			}
			return ctx.mem.string_value(ctx.strt[idx])
		}
		.cstring {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= ctx.strt.len {
				return error('(${@code.file}:${@code.line}) CSTRING idx ${idx} out of bounds'@error)
			}
			// Save C string via `alloc_cstring` so a VM loading this can get the string.
			return ctx.mem.alloc_cstring(ctx.strt[idx])
		}
		.ffi_symbol {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= ctx.ffis.len {
				return error('(${@code.file}:${@code.line}) FFISYM idx ${idx} out of bounds'@error)
			}
			return ctx.mem.code_object_value(.ffi_symbol, ctx.ffis[idx])
		}
		.fn {
			idx :: int(r.read_varint()!)
			if idx < 0 || idx >= parents.len {
				return error('(${@code.file}:${@code.line}) FN idx ${idx} out of bounds (have ${parents.len}. Only references to earlier FN emits are supported)'@error)
			}
			return ctx.mem.code_object_value(.fn, parents[idx])
		}
		.void, .char, .array, .fixed_array, .map, .struct, .union, .enum, .alias, .ffi_lib {
			// NOTE: these should match `encode_constant`
			return error('(${@code.file}:${@code.line}) decode_constant: kind ${wbc_type} is not valid as a constant (raw 0x${raw:x})'@error)
		}
	}
	return error('(${@code.file}:${@code.line}) unknown constant type 0x${raw:x}'@error)
}

fn (buf WByteCode) read_string_pool(al mem.Allocator) ![]string {
	r := Reader{
		buf:       buf
		allocator: al
	}
	n := int(r.read_varint()!)
	out := []string{cap: n, @allocator: al}
	for _ in 0..n {
		ln := int(r.read_varint()!)
		out << r.read_string(ln)!
	}
	return out
}

// read_libs decodes the LIBS section into `ffi_lib` TypeIds.
fn (buf WByteCode) read_libs(ctx &LoadCtx) ![]types.TypeId {
	r := Reader{
		buf:       buf
		allocator: ctx.allocator
	}
	n := int(r.read_varint()!)
	out := []types.TypeId{cap: n, @allocator: ctx.allocator}
	for _ in 0..n {
		tnum :: int(r.read_varint()!)
		if tnum < 0 || tnum > 1 {
			return error('(${@code.file}:${@code.line}) LIBS lib type ${tnum} out of range'@error)
		}
		name_idx :: int(r.read_varint()!)
		if name_idx < 0 || name_idx >= ctx.strt.len {
			return error('(${@code.file}:${@code.line}) LIBS name idx ${name_idx} out of bounds'@error)
		}
		out << ctx.ts.add(types.TypeRec{
			kind: .ffi_lib
			data: types.TypeData{
				ffi: types.FFIData{
					ident:    ctx.strt[name_idx]
					ffi_user: tnum == 1
				}
			}
		})
	}
	return out
}

fn (buf WByteCode) read_rt_types(ctx &LoadCtx) ! {
	r := Reader{
		buf:       buf
		allocator: ctx.allocator
	}
	memory := ctx.mem
	count := int(r.read_varint()!)
	entries := []bytecode.RtType{cap: count, @allocator: ctx.allocator}
	keys := []string{cap: count, @allocator: ctx.allocator}
	for _ in 0..count {
		kind_raw := r.read_u8()!
		kind :: bytecode.RtKind(kind_raw)
		ident_idx :: int(r.read_varint()!)
		key_idx :: int(r.read_varint()!)
		if ident_idx < 0 || ident_idx >= ctx.idnt.len {
			return error('(${@code.file}:${@code.line}) RTTY ident IDNT idx ${ident_idx} out of bounds'@error)
		}
		if key_idx < 0 || key_idx >= ctx.strt.len {
			return error('(${@code.file}:${@code.line}) RTTY key STRT idx ${key_idx} out of bounds'@error)
		}
		prim_raw := r.read_u8()!
		prim :: types.Prim(prim_raw)
		elem :: u16(r.read_varint()!)
		len :: u32(r.read_varint()!)
		map_key :: u16(r.read_varint()!)
		decl_size :: u32(r.read_varint()!)
		decl_align :: u32(r.read_varint()!)
		fields_n := int(r.read_varint()!)
		fields := []bytecode.RtField{cap: fields_n, @allocator: ctx.allocator}
		for _ in 0..fields_n {
			name_idx :: int(r.read_varint()!)
			if name_idx < 0 || name_idx >= ctx.idnt.len {
				return error('(${@code.file}:${@code.line}) RTTY field IDNT idx ${name_idx} out of bounds'@error)
			}
			field_tid :: u16(r.read_varint()!)
			// an enum variant value, the offset of other fields is computed by `RtTypeTable.compute_layouts`
			enum_value :: if kind == .enum { u32(r.read_varint()!) } else { u32(0) }
			fields << bytecode.RtField{
				name:    ctx.idnt[name_idx]
				type_id: field_tid
				offset:  enum_value
			}
		}
		entries << bytecode.RtType{
			kind:       kind
			ident:      ctx.idnt[ident_idx]
			prim:       prim
			elem:       elem
			len:        len
			map_key:    map_key
			fields:     fields
			decl_size:  decl_size
			decl_align: decl_align
		}
		keys << ctx.strt[key_idx]
	}
	for rt in entries {
		for f in rt.fields {
			if int(f.type_id) >= count {
				return error('(${@code.file}:${@code.line}) RTTY field type id ${f.type_id} out of bounds'@error)
			}
		}
		if int(rt.elem) >= count || int(rt.map_key) >= count {
			return error('(${@code.file}:${@code.line}) RTTY element type id ${rt.elem} out of bounds'@error)
		}
	}
	memory.restore_rt_types(entries, keys)
	global_slots_n := int(r.read_varint()!)
	memory.global_slots.clear()
	for _ in 0..global_slots_n {
		memory.global_slots << bytecode.DataSlot{
			type_id: ctx.read_type_id(&r)!
		}
	}
}

fn (buf WByteCode) read_ffis(ctx &LoadCtx) ![]bytecode.FFISymbol {
	r := Reader{
		buf:       buf
		allocator: ctx.allocator
	}
	n := int(r.read_varint()!)
	out := []bytecode.FFISymbol{cap: n, @allocator: ctx.allocator}
	for _ in 0..n {
		name_idx :: int(r.read_varint()!)
		lib_idx :: int(r.read_varint()!)
		sym_idx :: int(r.read_varint()!)
		is_getter :: r.read_u8()! != 0
		if name_idx < 0 || name_idx >= ctx.idnt.len {
			return error('(${@code.file}:${@code.line}) FFIS name idx ${name_idx} out of bounds'@error)
		}
		if lib_idx < 0 || lib_idx >= ctx.libs.len {
			return error('(${@code.file}:${@code.line}) FFIS lib idx ${lib_idx} out of bounds'@error)
		}
		if sym_idx < 0 || sym_idx >= ctx.strt.len {
			return error('(${@code.file}:${@code.line}) FFIS sym idx ${sym_idx} out of bounds'@error)
		}
		typ :: decode_type(&r, ctx)!
		lib_tid := ctx.libs[lib_idx]
		lrec :: ctx.ts.get(lib_tid)
		sym :: bytecode.FFISymbol{
			name:    ctx.idnt[name_idx]
			type:    typ
			foreign: types.Foreign{
				type:      lib_tid
				symbol:    ctx.strt[sym_idx]
				is_getter: is_getter
				lib:       lrec.data.ffi.ident
				is_system: !lrec.data.ffi.ffi_user
			}
		}
		out << sym
	}
	return out
}

fn idnt_at(ctx &LoadCtx, idx int) !string {
	if idx < 0 || idx >= ctx.idnt.len {
		return error('(${@code.file}:${@code.line}) IDNT idx ${idx} out of bounds (${ctx.idnt.len})'@error)
	}
	return ctx.idnt[idx]
}

fn strt_at(ctx &LoadCtx, idx int) !string {
	if idx < 0 || idx >= ctx.strt.len {
		return error('(${@code.file}:${@code.line}) STRT idx ${idx} out of bounds (${ctx.strt.len})'@error)
	}
	return ctx.strt[idx]
}

fn lib_at(ctx &LoadCtx, idx int) !types.TypeId {
	if idx < 0 || idx >= ctx.libs.len {
		return error('(${@code.file}:${@code.line}) LIBS idx ${idx} out of bounds (${ctx.libs.len})'@error)
	}
	return ctx.libs[idx]
}

fn prim_from_int(n int) !types.Prim {
	if n < 0 || n > int(types.Prim.untyped_rune) {
		return error('(${@code.file}:${@code.line}) types.Prim ${n} out of range (max ${int(types.Prim.untyped_rune)})'@error)
	}
	return types.Prim(n)
}

fn type_from_prim(t types.Prim) !Type {
	match t {
		.bool {
			return .bool
		}
		.i8 {
			return .i8
		}
		.i16 {
			return .i16
		}
		.i32 {
			return .i32
		}
		.int {
			return .int
		}
		.i64 {
			return .i64
		}
		.isize {
			return .isize
		}
		.u8 {
			return .u8
		}
		.u16 {
			return .u16
		}
		.u32 {
			return .u32
		}
		.u64 {
			return .u64
		}
		.usize {
			return .usize
		}
		.f32 {
			return .f32
		}
		.f64 {
			return .f64
		}
		.char {
			return .char
		}
		.unknown, .untyped_bool, .untyped_int, .untyped_rune, .untyped_float {
			// NOTE: please keep this exhaustive so adding a new `types.Prim` variant will get noticed
			return error('(${@code.file}:${@code.line}) unexpected "${t.name()}" from W type'@error)
		}
	}
	return error('(${@code.file}:${@code.line}) unreachable'@error)
}

fn (t Type) prim_type() !types.Prim {
	match t {
		.bool {
			return .bool
		}
		.i8 {
			return .i8
		}
		.i16 {
			return .i16
		}
		.i32 {
			return .i32
		}
		.int {
			return .int
		}
		.i64 {
			return .i64
		}
		.isize {
			return .isize
		}
		.u8 {
			return .u8
		}
		.u16 {
			return .u16
		}
		.u32 {
			return .u32
		}
		.u64 {
			return .u64
		}
		.usize {
			return .usize
		}
		.f32 {
			return .f32
		}
		.f64 {
			return .f64
		}
		.char {
			return .char
		}
		.nil, .void, .rune, .string, .cstring, .array, .fixed_array, .map, .struct, .union, .enum, .alias, .fn, .ffi_symbol, .ffi_lib {
			// NOTE: please keep this exhaustive so adding a new `Type` variant will get noticed
			return error('(${@code.file}:${@code.line}) unexpected "${t}" to W type'@error)
		}
	}
	return error('(${@code.file}:${@code.line}) unreachable'@error)
}

fn decode_type(r &Reader, ctx &LoadCtx) !types.TypeId {
	refs := r.read_u8()!
	wbc_type := r.read_u8()!
	result := decode_type_body(r, ctx, wbc_type, refs)!
	return ctx.ts.with_refs(result, int(refs))
}

fn decode_type_body(r &Reader, ctx &LoadCtx, raw u8, refs u8) !types.TypeId {
	ts := ctx.ts
	wbc_type := Type(raw)
	match wbc_type {
		.nil {
			return ts.with_refs(ts.tid_nil(), int(refs))
		}
		.void {
			return ts.with_refs(ts.tid_void(), int(refs))
		}
		.string {
			return ts.with_refs(ts.tid_string(), int(refs))
		}
		.rune {
			return ts.with_refs(ts.tid_rune(), int(refs))
		}
		.bool, .i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64, .char {
			wt := wbc_type.prim_type() or {
				return error('(${@code.file}:${@code.line}) decode_type_body: kind ${wbc_type}: ${err.msg()}'@error)
			}
			return ts.with_refs(ts.add_primitive(wt), int(refs))
		}
		.array {
			vt := decode_type(r, ctx)!
			return ts.add(types.TypeRec{
				kind: .array
				refs: int(refs)
				data: types.TypeData{
					wrap: types.WrapData{
						value_type: vt
					}
				}
			})
		}
		.fixed_array {
			ln :: int(r.read_varint()!)
			vt := decode_type(r, ctx)!
			return ts.add(types.TypeRec{
				kind: .fixed_array
				refs: int(refs)
				data: types.TypeData{
					fa: types.FixedArrayData{
						value_type: vt
						len:        ln
					}
				}
			})
		}
		.map {
			kt :: decode_type(r, ctx)!
			vt :: decode_type(r, ctx)!
			return ts.add(types.TypeRec{
				kind: .map_type
				refs: int(refs)
				data: types.TypeData{
					mp: types.MapData{
						key_type:   kt
						value_type: vt
					}
				}
			})
		}
		.struct {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			scope_id := idnt_at(ctx, int(r.read_varint()!))!
			is_foreign := r.read_u8()! != 0
			nfields := int(r.read_varint()!)
			fields := []types.TypeField{cap: nfields, @allocator: ctx.ts.allocator}
			for _ in 0..nfields {
				fidx := int(r.read_varint()!)
				field_ident := idnt_at(ctx, fidx)!
				ft := decode_type(r, ctx)!
				fields << types.TypeField{
					ident: field_ident
					tid:   ft
				}
			}
			return ts.add(types.TypeRec{
				kind: .struct_type
				refs: int(refs)
				data: types.TypeData{
					st: types.StructData{
						ident:      ident
						scope_id:   scope_id
						fields:     fields
						is_foreign: is_foreign
					}
				}
			})
		}
		.union {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			scope_id := idnt_at(ctx, int(r.read_varint()!))!
			is_foreign :: r.read_u8()! != 0
			nfields := int(r.read_varint()!)
			fields := []types.TypeField{cap: nfields, @allocator: ctx.ts.allocator}
			for _ in 0..nfields {
				fidx := int(r.read_varint()!)
				field_ident := idnt_at(ctx, fidx)!
				ft :: decode_type(r, ctx)!
				fields << types.TypeField{
					ident: field_ident
					tid:   ft
				}
			}
			return ts.add(types.TypeRec{
				kind: .union_type
				refs: int(refs)
				data: types.TypeData{
					st: types.StructData{
						ident:      ident
						scope_id:   scope_id
						fields:     fields
						is_foreign: is_foreign
					}
				}
			})
		}
		.enum {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			scope_id :: idnt_at(ctx, int(r.read_varint()!))!
			as_type := int(r.read_varint()!)
			as_prim :: prim_from_int(as_type)!
			nfields := int(r.read_varint()!)
			fields := []types.EnumField{cap: nfields, @allocator: ctx.ts.allocator}
			for _ in 0..nfields {
				fidx := int(r.read_varint()!)
				field_ident :: idnt_at(ctx, fidx)!
				val :: i64_from_u64(r.read_u64()!)
				fields << types.EnumField{
					ident: field_ident
					value: val
				}
			}
			return ts.add(types.TypeRec{
				kind: .enum_type
				refs: int(refs)
				data: types.TypeData{
					en: types.EnumData{
						ident:       ident
						scope_id:    scope_id
						enum_fields: fields
						as_prim:     as_prim
					}
				}
			})
		}
		.alias {
			ident_idx := int(r.read_varint()!)
			ident :: idnt_at(ctx, ident_idx)!
			tt :: decode_type(r, ctx)!
			return ts.add(types.TypeRec{
				kind: .alias_type
				refs: int(refs)
				data: types.TypeData{
					al: types.AliasData{
						ident:      ident
						value_type: tt
					}
				}
			})
		}
		.fn {
			nparams := int(r.read_varint()!)
			params := []types.ParamRec{cap: nparams, @allocator: ctx.ts.allocator}
			for _ in 0..nparams {
				pidx := int(r.read_varint()!)
				param_ident :: idnt_at(ctx, pidx)!
				pt :: decode_type(r, ctx)!
				params << types.ParamRec{
					ident: param_ident
					tid:   pt
				}
			}
			has_rt :: r.read_u8()!
			return_type := types.c_tid_nothing
			if has_rt != 0 {
				return_type = decode_type(r, ctx)!
			}
			has_foreign :: r.read_u8()!
			if has_foreign != 0 {
				// NOTE: the port's `FnData` carries no foreign binding, the FFIS entry does
				lib_idx := int(r.read_varint()!)
				_ = lib_at(ctx, lib_idx)!
				sym_idx := int(r.read_varint()!)
				_ = strt_at(ctx, sym_idx)!
				_ = r.read_u8()!
			}
			return ts.add(types.TypeRec{
				kind: .fn_type
				refs: int(refs)
				data: types.TypeData{
					fnt: types.FnData{
						params:      params
						return_type: return_type
					}
				}
			})
		}
		.ffi_lib {
			lib_idx := int(r.read_varint()!)
			lib_tid := lib_at(ctx, lib_idx)!
			return ts.with_refs(lib_tid, int(refs))
		}
		.cstring, .ffi_symbol {
			return error('(${@code.file}:${@code.line}) decode_type_body: kind ${wbc_type} is not valid in a type (raw 0x${raw:x})'@error)
		}
	}
	return error('(${@code.file}:${@code.line}) unknown type 0x${raw:x}'@error)
}

// Reader is a positioned byte buffer reader.
struct Reader {
	buf       []u8
	pos       int
	allocator mem.Allocator
}

fn (r &Reader) read_u8() !u8 {
	if r.pos >= r.buf.len {
		return error('read_u8: EOF at pos ${r.pos}'@error)
	}
	b :: r.buf[r.pos]
	r.pos++
	return b
}

fn (r &Reader) read_u16() !u16 {
	hi := u16(r.read_u8()!)
	lo :: u16(r.read_u8()!)
	return (hi << 8) | lo
}

fn (r &Reader) read_u32() !u32 {
	a := u32(r.read_u8()!)
	b := u32(r.read_u8()!)
	c := u32(r.read_u8()!)
	d :: u32(r.read_u8()!)
	return (a << 24) | (b << 16) | (c << 8) | d
}

fn (r &Reader) read_u64() !u64 {
	v := u64(0)
	for _ in 0..8 {
		b := r.read_u8()!
		v = (v << 8) | u64(b)
	}
	return v
}

fn (r &Reader) read_varint() !u64 {
	result := u64(0)
	shift := u32(0)
	for _ in 0..c_varint_max_bytes {
		b :: r.read_u8()!
		result = result | (u64(b & c_varint_payload_mask) << shift)
		if b & c_varint_cont_bit == 0 {
			return result
		}
		shift += c_varint_payload_bits
	}
	return error('varint too long'@error)
}

fn (r &Reader) read_bytes(n int) !WByteCode {
	if r.pos + n > r.buf.len {
		return error('read_bytes: EOF (need ${n} from ${r.pos}, have ${r.buf.len})'@error)
	}
	out :WByteCode: r.buf.slice_clone(r.pos, r.pos + n, r.allocator)
	r.pos += n
	return out
}

// read_string returns the next `n` bytes as a NUL terminated string (V's `bytes.bytestr()`).
fn (r &Reader) read_string(n int) !string {
	if r.pos + n > r.buf.len {
		return error('read_string: EOF (need ${n} from ${r.pos}, have ${r.buf.len})'@error)
	}
	sp := &u8(r.allocator.alloc(u64(n + 1)))
	if n > 0 {
		mem.memcpy(sp, &u8(r.buf.data) + r.pos, isize(n))
	}
	sp[n] = u8(0)
	r.pos += n
	out :string: string{
		str: sp
		len: u32(n)
	}
	return out
}

@[inline]
fn (out &WByteCode) write_u16(v u16) {
	out << u8((v >> 8) & 0xff)
	out << u8(v & 0xff)
}

fn (out &WByteCode) write_u32(v u32) {
	out << u8((v >> 24) & 0xff)
	out << u8((v >> 16) & 0xff)
	out << u8((v >> 8) & 0xff)
	out << u8(v & 0xff)
}

fn (out &WByteCode) write_u64(v u64) {
	out << u8((v >> 56) & 0xff)
	out << u8((v >> 48) & 0xff)
	out << u8((v >> 40) & 0xff)
	out << u8((v >> 32) & 0xff)
	out << u8((v >> 24) & 0xff)
	out << u8((v >> 16) & 0xff)
	out << u8((v >> 8) & 0xff)
	out << u8(v & 0xff)
}

@[inline]
fn (out &WByteCode) write_i8(v i8) {
	out << u8(v)
}

fn (out WByteCode) write_i16(v i16) {
	out.write_u16(u16(v))
}

fn (out WByteCode) write_i32(v i32) {
	out.write_u32(u32(v))
}

fn (out WByteCode) write_i64(v i64) {
	out.write_u64(u64(v))
}

fn (out &WByteCode) write_varint(v u64) {
	x := v
	for {
		b := u8(x & c_varint_payload_mask)
		x = x >> c_varint_payload_bits
		if x != 0 {
			b = b | c_varint_cont_bit
			out << b
		} else {
			out << b
			break
		}
	}
}

@[inline]
fn i64_from_u64(u u64) i64 {
	return i64(u)
}

$load './stream_load.w'
