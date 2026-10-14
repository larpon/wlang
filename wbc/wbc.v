// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module wbc

import w
import w.bytecode as bc
import w.vm
import w.types

// .wbc file format
// NOTE: This is NOT a stable format. It is currently a quick and dirty hack to be able to save and load W bytecode
// to/from raw bytes. The current usecase is to be able to ship self contained executables that boot a W VM and loads
// + executes the saved W bytecode

pub type WByteCode = []u8

pub fn WByteCode.new() WByteCode {
	return []u8{}
}

pub const c_magic = u32(0x57424300) // 'W' 'B' 'C' '\0'
pub const c_version_major = u16(0)
pub const c_version_minor = u16(1)

@[flag]
pub enum Flag as u32 {
	has_context
	host_64bit
}

pub const c_tag_strt = u32(0x53545254) // 'STRT'
pub const c_tag_idnt = u32(0x49444E54) // 'IDNT'
pub const c_tag_libs = u32(0x4C494253) // 'LIBS'
pub const c_tag_type = u32(0x54595045) // 'TYPE'
pub const c_tag_ffis = u32(0x46464953) // 'FFIS'
pub const c_tag_rtty = u32(0x52545459) // 'RTTY'
pub const c_tag_fns_ = u32(0x464E5320) // 'FNS '
pub const c_tag_root = u32(0x524F4F54) // 'ROOT'
pub const c_tag_end_ = u32(0x454E4420) // 'END '

// LEB128 / varint constants
const c_varint_payload_bits = u32(7)
const c_varint_payload_mask = u8(0x7f)
const c_varint_cont_bit = u8(0x80)
const c_varint_max_bytes = 10

fn (buf WByteCode) u16_be(off int) u16 {
	return (u16(buf[off]) << 8) | u16(buf[off + 1])
}

fn (buf WByteCode) u32_be(off int) u32 {
	return (u32(buf[off]) << 24) | (u32(buf[off + 1]) << 16) | (u32(buf[off + 2]) << 8) | u32(buf[
		off + 3])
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

fn Type.from_bc_value(v bc.Value, mem &vm.Memory) !Type {
	return match v.type {
		.nil {
			Type.nil
		}
		.bool {
			Type.bool
		}
		.i8 {
			Type.i8
		}
		.i16 {
			Type.i16
		}
		.i32 {
			Type.i32
		}
		.int {
			Type.int
		}
		.i64 {
			Type.i64
		}
		.isize {
			Type.isize
		}
		.u8 {
			Type.u8
		}
		.u16 {
			Type.u16
		}
		.u32 {
			Type.u32
		}
		.u64 {
			Type.u64
		}
		.usize {
			Type.usize
		}
		.f32 {
			Type.f32
		}
		.f64 {
			Type.f64
		}
		.rune {
			Type.rune
		}
		.ffi_symbol {
			Type.ffi_symbol
		}
		.fn {
			Type.fn
		}
		.agg {
			if mem == unsafe { nil } {
				return error('(${@FILE_LINE}) saving an aggregate constant requires `vm.Memory`')
			}
			rt := mem.rt_types.get(v.type_id)
			if rt.kind != .string {
				return error('(${@FILE_LINE}) cannot serialize a "${rt.ident}" constant')
			}
			Type.string
		}
		.ptr {
			if mem == unsafe { nil } {
				return error('(${@FILE_LINE}) saving a pointer constant requires `vm.Memory`')
			}
			addr := v.addr()
			_ = mem.cstrings[addr] or {
				return error('(${@FILE_LINE}) pointer constant 0x${addr.hex()} not registered as a cstring literal. Can not serialize unknown pointer constants')
			}
			Type.cstring
		}
		.closure {
			return error('(${@FILE_LINE}) closures cannot be serialized as constants')
		}
	}
}

fn (mut buf WByteCode) encode_constant(mut ctx SaveCtx, v bc.Value) ! {
	kind := Type.from_bc_value(v, ctx.mem)!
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
			buf << u8(Type.f32)
			buf.write_u32(f32_to_bits(v.as_f32()))
		}
		.f64 {
			buf << u8(Type.f64)
			buf.write_u64(f64_to_bits(v.as_f64()))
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
			addr := v.addr()
			cstr := ctx.mem.cstrings[addr] or {
				return error('(${@FILE_LINE}) cstring at 0x${addr.hex()} is gone')
			}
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
			return error('(${@FILE_LINE}) unreachable: ${kind} is not a valid constant')
		}
	}
}

fn (mut out WByteCode) write_header(has_context bool) {
	out.write_u32(c_magic)
	out.write_u16(c_version_major)
	out.write_u16(c_version_minor)
	mut flags := Flag.zero()
	if has_context {
		flags.set(.has_context)
	}
	if sizeof(voidptr) == 8 {
		flags.set(.host_64bit)
	}
	out.write_u32(u32(flags))
	out << u8(bc.c_sizeof_value)
	for _ in 0 .. 11 {
		out << u8(0)
	}
}

fn (mut out WByteCode) write_section(tag u32, payload WByteCode) {
	out.write_u32(tag)
	out.write_u32(u32(payload.len))
	out << payload
}

// encode_type encodes a `types.Type` into `ctx`.
fn (mut buf WByteCode) encode_type(t types.Type, mut ctx SaveCtx) ! {
	buf << t.refs()
	match t {
		types.Nil {
			buf << u8(Type.nil)
		}
		types.Void {
			buf << u8(Type.void)
		}
		types.String {
			buf << u8(Type.string)
		}
		types.Rune {
			buf << u8(Type.rune)
		}
		types.Primitive {
			kind := Type.from_w_type(t.type) or {
				return error('(${@FILE_LINE}) primitive conversion of ${t.type} failed: ${err.msg()}')
			}
			buf << u8(kind)
		}
		types.Array {
			buf << u8(Type.array)
			buf.encode_type(t.value_type, mut ctx)!
		}
		types.FixedArray {
			buf << u8(Type.fixed_array)
			buf.write_varint(u64(t.len))
			buf.encode_type(t.value_type, mut ctx)!
		}
		types.Map {
			buf << u8(Type.map)
			buf.encode_type(t.key_type, mut ctx)!
			buf.encode_type(t.value_type, mut ctx)!
		}
		types.Struct {
			buf << u8(Type.struct)
			ident_idx := ctx.intern_idnt(t.ident)
			buf.write_varint(u64(ident_idx))
			buf.write_varint(u64(ctx.intern_idnt(t.scope_id)))
			buf << if t.is_foreign { u8(1) } else { u8(0) }
			buf.write_varint(u64(t.fields.len))
			for field in t.fields {
				fidx := ctx.intern_idnt(field.ident)
				buf.write_varint(u64(fidx))
				buf.encode_type(field.type, mut ctx)!
			}
		}
		types.Union {
			buf << u8(Type.union)
			ident_idx := ctx.intern_idnt(t.ident)
			buf.write_varint(u64(ident_idx))
			buf.write_varint(u64(ctx.intern_idnt(t.scope_id)))
			buf << if t.is_foreign { u8(1) } else { u8(0) }
			buf.write_varint(u64(t.fields.len))
			for field in t.fields {
				fidx := ctx.intern_idnt(field.ident)
				buf.write_varint(u64(fidx))
				buf.encode_type(field.type, mut ctx)!
			}
		}
		types.Enum {
			buf << u8(Type.enum)
			ident_idx := ctx.intern_idnt(t.ident)
			buf.write_varint(u64(ident_idx))
			buf.write_varint(u64(ctx.intern_idnt(t.scope_id)))
			buf.write_varint(u64(int(t.as_type)))
			buf.write_varint(u64(t.fields.len))
			for field in t.fields {
				fidx := ctx.intern_idnt(field.ident)
				buf.write_varint(u64(fidx))
				buf.write_i64(field.value)
			}
		}
		types.Alias {
			buf << u8(Type.alias)
			ident_idx := ctx.intern_idnt(t.ident)
			buf.write_varint(u64(ident_idx))
			buf.encode_type(t.target_type, mut ctx)!
		}
		types.FnType {
			buf << u8(Type.fn)
			buf.write_varint(u64(t.params.len))
			for param in t.params {
				pidx := ctx.intern_idnt(param.ident)
				buf.write_varint(u64(pidx))
				buf.encode_type(param.type, mut ctx)!
			}
			if rt := t.return_type.get() {
				buf << u8(1)
				buf.encode_type(rt, mut ctx)!
			} else {
				buf << u8(0)
			}
			if foreign := t.foreign.get() {
				buf << u8(1)
				lib := foreign.type as types.FFILib
				lib_idx := ctx.intern_lib(lib)
				sym_idx := ctx.intern_str(foreign.symbol)
				buf.write_varint(u64(lib_idx))
				buf.write_varint(u64(sym_idx))
				buf << if foreign.is_getter { u8(1) } else { u8(0) }
			} else {
				buf << u8(0)
			}
		}
		types.FFILib {
			buf << u8(Type.ffi_lib)
			lib_idx := ctx.intern_lib(t)
			buf.write_varint(u64(lib_idx))
		}
		types.OptionType {
			buf.encode_type(t.value_type, mut ctx)!
		}
		types.ResultType {
			buf.encode_type(t.value_type, mut ctx)!
		}
		types.Err, types.TRef, types.Deferred, types.PolyParam, types.PolyValue {
			return error('(${@FILE_LINE}) encode_type: unsupported type "${t.ident()}" (${t})')
		}
	}
}

@[heap]
struct SaveCtx {
mut:
	mem &vm.Memory = unsafe { nil }

	strt_index map[string]int
	strt_order []string

	idnt_index map[string]int
	idnt_order []string

	lib_index map[string]int // key = '${w.FFILibType}|${lib_name}'
	lib_order []types.FFILib

	ffi_index map[string]int // key = '${name}|${symbol}|${is_getter}|${lib_key}'
	ffi_order []bc.FFISymbol

	fn_index  map[u64]int
	fn_order  []bc.Fn
	fns_blobs []WByteCode
	root_idx  int = -1
}

fn (mut ctx SaveCtx) intern_str(s string) int {
	if i := ctx.strt_index[s] {
		return i
	}
	i := ctx.strt_order.len
	ctx.strt_index[s] = i
	ctx.strt_order << s
	return i
}

fn (mut ctx SaveCtx) intern_idnt(s string) int {
	if i := ctx.idnt_index[s] {
		return i
	}
	i := ctx.idnt_order.len
	ctx.idnt_index[s] = i
	ctx.idnt_order << s
	return i
}

fn (mut ctx SaveCtx) intern_lib(lib types.FFILib) int {
	key := '${int(lib.type)}|${lib.lib}'
	if i := ctx.lib_index[key] {
		return i
	}
	ctx.intern_str(lib.lib)
	i := ctx.lib_order.len
	ctx.lib_index[key] = i
	ctx.lib_order << lib
	return i
}

fn (mut ctx SaveCtx) intern_ffi(sym bc.FFISymbol) int {
	lib := sym.foreign.type as types.FFILib
	lib_key := '${int(lib.type)}|${lib.lib}'
	key := '${sym.name}|${sym.foreign.symbol}|${sym.foreign.is_getter}|${lib_key}|${sym.type.ident()}'
	if i := ctx.ffi_index[key] {
		return i
	}
	i := ctx.ffi_order.len
	ctx.ffi_index[key] = i
	ctx.ffi_order << sym
	return i
}

fn (mut ctx SaveCtx) intern_fn(f bc.Fn) !int {
	addr := if f.chunk.code.len > 0 { u64(f.chunk.code.data) } else { u64(0) }
	if addr != 0 {
		if i := ctx.fn_index[addr] {
			return i
		}
	}
	for cv in f.chunk.constants {
		ctx.prewalk_value(cv)!
	}
	mut buf := WByteCode.new()
	buf.write_varint(u64(f.arity))
	buf.write_varint(u64(f.num_locals))
	buf.write_varint(u64(u8(f.uses_context)))
	buf.write_varint(u64(f.data_size))
	buf.write_varint(u64(u8(f.has_sret)))
	buf.write_varint(u64(f.context_offset))
	buf.write_varint(u64(f.param_copies.len))
	for pc in f.param_copies {
		buf.write_varint(u64(pc.slot))
		buf.write_varint(u64(pc.offset))
		buf.write_varint(u64(pc.type_id))
	}
	name_idx := ctx.intern_idnt(f.name)
	buf.write_varint(u64(name_idx))
	buf.write_varint(u64(f.chunk.code.len))
	buf << f.chunk.code
	buf.write_varint(u64(f.chunk.constants.len))
	for cv in f.chunk.constants {
		buf.encode_constant(mut ctx, cv)!
	}
	ctx.fns_blobs << buf
	idx := ctx.fns_blobs.len - 1
	if addr != 0 {
		ctx.fn_index[addr] = idx
	}
	return idx
}

fn (mut ctx SaveCtx) prewalk_value(v bc.Value) ! {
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
			lib := fs.foreign.type as types.FFILib
			ctx.intern_lib(lib)
			ctx.intern_str(fs.foreign.symbol)
			ctx.intern_ffi(fs)
			ctx.prewalk_type(fs.type)
		}
		// NOTE: please keep this exhaustive so adding a new `bc.ValueType` variants will get noticed
		.nil, .bool, .i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32,
		.f64, .rune, .closure, .ptr {}
	}
}

fn (mut ctx SaveCtx) prewalk_type(t types.Type) {
	match t {
		// NOTE: please keep this exhaustive so adding a new `bc.ValueType` variants will get noticed
		types.Err, types.TRef, types.Deferred, types.Primitive, types.Nil, types.Void,
		types.String, types.Rune, types.PolyParam, types.PolyValue {}
		types.Array {
			ctx.prewalk_type(t.value_type)
		}
		types.FixedArray {
			ctx.prewalk_type(t.value_type)
		}
		types.Map {
			ctx.prewalk_type(t.key_type)
			ctx.prewalk_type(t.value_type)
		}
		types.Struct {
			ctx.intern_idnt(t.ident)
			ctx.intern_idnt(t.scope_id)
			for field in t.fields {
				ctx.intern_idnt(field.ident)
				ctx.prewalk_type(field.type)
			}
		}
		types.Union {
			ctx.intern_idnt(t.ident)
			ctx.intern_idnt(t.scope_id)
			for field in t.fields {
				ctx.intern_idnt(field.ident)
				ctx.prewalk_type(field.type)
			}
		}
		types.Enum {
			ctx.intern_idnt(t.ident)
			ctx.intern_idnt(t.scope_id)
			for field in t.fields {
				ctx.intern_idnt(field.ident)
			}
		}
		types.Alias {
			ctx.intern_idnt(t.ident)
			ctx.prewalk_type(t.target_type)
		}
		types.FnType {
			for param in t.params {
				ctx.intern_idnt(param.ident)
				ctx.prewalk_type(param.type)
			}
			if rt := t.return_type.get() {
				ctx.prewalk_type(rt)
			}
			if foreign := t.foreign.get() {
				lib := foreign.type as types.FFILib
				ctx.intern_lib(lib)
				ctx.intern_str(foreign.symbol)
			}
		}
		types.FFILib {
			ctx.intern_lib(t)
		}
		types.OptionType {
			ctx.prewalk_type(t.value_type)
		}
		types.ResultType {
			ctx.prewalk_type(t.value_type)
		}
	}
}

// save saves a compiled program closure to `.wbc` bytes
pub fn save(closure bc.Closure, has_context bool, mem &vm.Memory) !WByteCode {
	mut ctx := &SaveCtx{
		mem: mem
	}
	ctx.root_idx = ctx.intern_fn(closure.fun)!

	// RTTY: runtime type table
	mut rtty := WByteCode.new()
	rtty.write_varint(u64(mem.globals_data_size))
	rtty.write_varint(u64(mem.rt_types.types.len))
	for i, rt in mem.rt_types.types {
		rtty << u8(rt.kind)
		rtty.write_varint(u64(ctx.intern_idnt(rt.ident)))
		rtty.write_varint(u64(ctx.intern_str(mem.rt_types.key_of(u16(i)))))
		rtty.write_varint(u64(rt.size))
		rtty.write_varint(u64(rt.align))
		rtty << u8(rt.prim)
		rtty.write_varint(u64(rt.elem))
		rtty.write_varint(u64(rt.len))
		rtty.write_varint(u64(rt.fields.len))
		for f in rt.fields {
			rtty.write_varint(u64(ctx.intern_idnt(f.name)))
			rtty.write_varint(u64(f.type_id))
			rtty.write_varint(u64(f.offset))
		}
	}
	mut out := WByteCode.new()
	out.write_header(has_context)

	// STRT
	mut strt := WByteCode.new()
	strt.write_varint(u64(ctx.strt_order.len))
	for s in ctx.strt_order {
		strt.write_varint(u64(s.len))
		if s.len > 0 {
			strt << s.bytes()
		}
	}
	out.write_section(c_tag_strt, strt)

	// IDNT
	mut idnt := WByteCode.new()
	idnt.write_varint(u64(ctx.idnt_order.len))
	for s in ctx.idnt_order {
		idnt.write_varint(u64(s.len))
		if s.len > 0 {
			idnt << s.bytes()
		}
	}
	out.write_section(c_tag_idnt, idnt)

	out.write_section(c_tag_rtty, rtty)

	// LIBS (optional)
	if ctx.lib_order.len > 0 {
		mut libs := WByteCode.new()
		libs.write_varint(u64(ctx.lib_order.len))
		for lib in ctx.lib_order {
			libs.write_varint(u64(int(lib.type)))
			lib_idx := ctx.strt_index[lib.lib] or {
				return error('(${@FILE_LINE}) LIBS: lib name "${lib.lib}" not interned in STRT (prewalk bug)')
			}
			libs.write_varint(u64(lib_idx))
		}
		out.write_section(c_tag_libs, libs)
	}

	// FFIS (optional)
	if ctx.ffi_order.len > 0 {
		mut ffis := WByteCode.new()
		ffis.write_varint(u64(ctx.ffi_order.len))
		for fs in ctx.ffi_order {
			name_idx := ctx.intern_idnt(fs.name)
			sym_idx := ctx.intern_str(fs.foreign.symbol)
			lib := fs.foreign.type as types.FFILib
			lib_idx := ctx.intern_lib(lib)
			ffis.write_varint(u64(name_idx))
			ffis.write_varint(u64(lib_idx))
			ffis.write_varint(u64(sym_idx))
			ffis << if fs.foreign.is_getter { u8(1) } else { u8(0) }
			ffis.encode_type(fs.type, mut ctx)!
		}
		out.write_section(c_tag_ffis, ffis)
	}

	// FNS
	mut fns := WByteCode.new()
	fns.write_varint(u64(ctx.fns_blobs.len))
	for blob in ctx.fns_blobs {
		fns.write_varint(u64(blob.len))
		fns << blob
	}
	out.write_section(c_tag_fns_, fns)

	// ROOT
	mut root := WByteCode.new()
	root.write_varint(u64(ctx.root_idx))
	out.write_section(c_tag_root, root)

	// END
	out.write_section(c_tag_end_, WByteCode.new())

	return out
}

// TODO: is this even necessary? We could convert back and forth automatically?
fn verify_host_compat(flags Flag, value_width u8) ! {
	if value_width != u8(bc.c_sizeof_value) {
		return error('(${@FILE_LINE}) bc.Value size mismatch saver=${value_width}, loader=${bc.c_sizeof_value}')
	}
	host_64 := sizeof(voidptr) == 8
	saved_64 := flags.has(.host_64bit)
	if saved_64 != host_64 {
		return error('(${@FILE_LINE}) host bit mismatch: saved as 64-bit=${saved_64}, loader 64-bit=${host_64}')
	}
}

@[heap]
struct LoadCtx {
mut:
	mem  &vm.Memory = unsafe { nil }
	strt []string
	idnt []string
	libs []types.FFILib
	ffis []bc.FFISymbol
}

pub struct LoadedProgram {
pub:
	closure     bc.Closure
	has_context bool
}

// load consumes a `.wbc` byte buffer into a runnable closure. `mem` must outlive the closure.
pub fn load(buf WByteCode, mut mem vm.Memory) !LoadedProgram {
	mut r := Reader{
		buf: buf
	}
	magic := r.read_u32()!
	if magic != c_magic {
		return error('(${@FILE_LINE}) bad magic 0x${magic.hex()} (expected 0x${c_magic.hex()})')
	}
	ver_major := r.read_u16()!
	ver_minor := r.read_u16()!
	if ver_major != c_version_major {
		return error('(${@FILE_LINE}) major version ${ver_major} not supported (loader = ${c_version_major})')
	}
	_ := ver_minor
	flags := unsafe { Flag(r.read_u32()!) }
	value_width := r.read_u8()!
	for _ in 0 .. 11 {
		_ = r.read_u8()!
	}
	verify_host_compat(flags, value_width)!
	has_context := flags.has(.has_context)

	mut ctx := &LoadCtx{
		mem: mem
	}
	mut fns_payload := WByteCode.new()
	mut fns_count := -1
	mut root_idx := -1

	for {
		tag := r.read_u32()!
		ln := r.read_u32()!
		section := r.read_bytes(int(ln))!
		match tag {
			c_tag_strt {
				ctx.strt = section.read_string_pool()!
			}
			c_tag_idnt {
				ctx.idnt = section.read_string_pool()!
			}
			c_tag_libs {
				ctx.libs = section.read_libs(ctx.strt)!
			}
			c_tag_ffis {
				ctx.ffis = section.read_ffis(mut ctx)!
			}
			c_tag_rtty {
				section.read_rt_types(mut ctx)!
			}
			c_tag_fns_ {
				fns_payload = section.clone()
				mut fr := Reader{
					buf: fns_payload
				}
				fns_count = int(fr.read_varint()!)
			}
			c_tag_root {
				mut rr := Reader{
					buf: section
				}
				root_idx = int(rr.read_varint()!)
			}
			c_tag_end_ {
				break
			}
			else {
				return error('(${@FILE_LINE}) unknown tag "${tag}"')
			}
		}
	}

	if fns_count < 0 || root_idx < 0 {
		return error('(${@FILE_LINE}) missing FNS/ROOT section')
	}
	if root_idx >= fns_count {
		return error('(${@FILE_LINE}) ROOT (${root_idx}) out of bounds (FNS count ${fns_count})')
	}

	mut fns := []bc.Fn{cap: fns_count}
	mut fr := Reader{
		buf: fns_payload
	}
	_ := fr.read_varint()! // re-read count for position
	for _ in 0 .. fns_count {
		blob_len := fr.read_varint()!
		blob := fr.read_bytes(int(blob_len))!
		fns << blob.decode_fn(mut ctx, fns)!
	}

	closure := bc.Closure{
		fun: fns[root_idx]
	}
	return LoadedProgram{
		closure:     closure
		has_context: has_context
	}
}

fn (buf WByteCode) decode_fn(mut ctx LoadCtx, parents []bc.Fn) !bc.Fn {
	mut r := Reader{
		buf: buf
	}
	arity := int(r.read_varint()!)
	num_locals := int(r.read_varint()!)
	uses_context := r.read_varint()! != 0
	data_size := u32(r.read_varint()!)
	has_sret := r.read_varint()! != 0
	context_offset := u32(r.read_varint()!)
	param_copies_n := int(r.read_varint()!)
	mut param_copies := []bc.ParamCopy{cap: param_copies_n}
	for _ in 0 .. param_copies_n {
		param_copies << bc.ParamCopy{
			slot:    u16(r.read_varint()!)
			offset:  u32(r.read_varint()!)
			type_id: u16(r.read_varint()!)
		}
	}
	name_idx := int(r.read_varint()!)
	if name_idx < 0 || name_idx >= ctx.idnt.len {
		return error('(${@FILE_LINE}) fn name IDNT idx ${name_idx} out of bounds')
	}
	name := ctx.idnt[name_idx]
	code_len := int(r.read_varint()!)
	code := r.read_bytes(code_len)!
	consts_n := int(r.read_varint()!)
	mut chunk := bc.Chunk{
		code:      code
		constants: []bc.Value{cap: consts_n}
	}
	for _ in 0 .. consts_n {
		v := decode_constant(mut r, mut ctx, parents)!
		chunk.constants << v
	}
	return bc.Fn{
		arity:          arity
		chunk:          chunk
		name:           name
		num_locals:     num_locals
		uses_context:   uses_context
		data_size:      data_size
		has_sret:       has_sret
		context_offset: context_offset
		param_copies:   param_copies
	}
}

fn decode_constant(mut r Reader, mut ctx LoadCtx, parents []bc.Fn) !bc.Value {
	type_id := u16(r.read_varint()!)
	raw := r.read_u8()!
	wbc_type := unsafe { Type(raw) }
	mut value := decode_constant_value(mut r, mut ctx, parents, wbc_type, raw)!
	value.type_id = type_id
	return value
}

fn decode_constant_value(mut r Reader, mut ctx LoadCtx, parents []bc.Fn, wbc_type Type, raw u8) !bc.Value {
	match wbc_type {
		.nil {
			return bc.c_nil_value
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
			return ctx.mem.make_value(f32_from_bits(r.read_u32()!))
		}
		.f64 {
			return ctx.mem.make_value(f64_from_bits(r.read_u64()!))
		}
		.rune {
			return ctx.mem.make_value(rune(r.read_u32()!))
		}
		.string {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= ctx.strt.len {
				return error('(${@FILE_LINE}) STRING idx ${idx} out of bounds')
			}
			return ctx.mem.string_value(ctx.strt[idx])
		}
		.cstring {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= ctx.strt.len {
				return error('(${@FILE_LINE}) CSTRING idx ${idx} out of bounds')
			}
			// Save C string via `alloc_cstring` so a VM loading this can get the string.
			return ctx.mem.alloc_cstring(ctx.strt[idx])
		}
		.ffi_symbol {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= ctx.ffis.len {
				return error('(${@FILE_LINE}) FFISYM idx ${idx} out of bounds')
			}
			return ctx.mem.code_object_value(.ffi_symbol, ctx.ffis[idx])
		}
		.fn {
			idx := int(r.read_varint()!)
			if idx < 0 || idx >= parents.len {
				return error('(${@FILE_LINE}) FN idx ${idx} out of bounds (have ${parents.len}. Only references to earlier FN emits are supported)')
			}
			return ctx.mem.code_object_value(.fn, parents[idx])
		}
		.void, .char, .array, .fixed_array, .map, .struct, .union, .enum, .alias, .ffi_lib {
			// NOTE: these should match `encode_constant`
			return error('(${@FILE_LINE}) decode_constant: kind ${wbc_type} is not valid as a constant (raw 0x${raw.hex()})')
		}
	}
	return error('(${@FILE_LINE}) unknown constant type 0x${raw.hex()}')
}

fn (buf WByteCode) read_string_pool() ![]string {
	mut r := Reader{
		buf: buf
	}
	n := int(r.read_varint()!)
	mut out := []string{cap: n}
	for _ in 0 .. n {
		ln := int(r.read_varint()!)
		bytes := r.read_bytes(ln)!
		out << bytes.bytestr()
	}
	return out
}

fn (buf WByteCode) read_libs(strt []string) ![]types.FFILib {
	mut r := Reader{
		buf: buf
	}
	n := int(r.read_varint()!)
	mut out := []types.FFILib{cap: n}
	for _ in 0 .. n {
		tnum := int(r.read_varint()!)
		ttype := w_ffilib_type_from_int(tnum)!
		name_idx := int(r.read_varint()!)
		if name_idx < 0 || name_idx >= strt.len {
			return error('(${@FILE_LINE}) LIBS name idx ${name_idx} out of bounds')
		}
		out << types.FFILib{
			lib:  strt[name_idx]
			type: ttype
		}
	}
	return out
}

// read_rt_types restores the runtime type table into the `Memory` being loaded into.
fn (buf WByteCode) read_rt_types(mut ctx LoadCtx) ! {
	mut r := Reader{
		buf: buf
	}
	mut memory := ctx.mem
	memory.globals_data_size = u32(r.read_varint()!)
	count := int(r.read_varint()!)
	mut entries := []bc.RtType{cap: count}
	mut keys := []string{cap: count}
	for _ in 0 .. count {
		kind := unsafe { bc.RtKind(r.read_u8()!) }
		ident_idx := int(r.read_varint()!)
		key_idx := int(r.read_varint()!)
		if ident_idx < 0 || ident_idx >= ctx.idnt.len {
			return error('(${@FILE_LINE}) RTTY ident IDNT idx ${ident_idx} out of bounds')
		}
		if key_idx < 0 || key_idx >= ctx.strt.len {
			return error('(${@FILE_LINE}) RTTY key STRT idx ${key_idx} out of bounds')
		}
		size := u32(r.read_varint()!)
		align := u32(r.read_varint()!)
		prim := unsafe { w.Type(r.read_u8()!) }
		elem := u16(r.read_varint()!)
		len := u32(r.read_varint()!)
		fields_n := int(r.read_varint()!)
		mut fields := []bc.RtField{cap: fields_n}
		for _ in 0 .. fields_n {
			name_idx := int(r.read_varint()!)
			if name_idx < 0 || name_idx >= ctx.idnt.len {
				return error('(${@FILE_LINE}) RTTY field IDNT idx ${name_idx} out of bounds')
			}
			fields << bc.RtField{
				name:    ctx.idnt[name_idx]
				type_id: u16(r.read_varint()!)
				offset:  u32(r.read_varint()!)
			}
		}
		entries << bc.RtType{
			kind:   kind
			ident:  ctx.idnt[ident_idx]
			size:   size
			align:  align
			prim:   prim
			elem:   elem
			len:    len
			fields: fields
		}
		keys << ctx.strt[key_idx]
	}
	memory.restore_rt_types(entries, keys)
}

fn (buf WByteCode) read_ffis(mut ctx LoadCtx) ![]bc.FFISymbol {
	mut r := Reader{
		buf: buf
	}
	n := int(r.read_varint()!)
	mut out := []bc.FFISymbol{cap: n}
	for _ in 0 .. n {
		name_idx := int(r.read_varint()!)
		lib_idx := int(r.read_varint()!)
		sym_idx := int(r.read_varint()!)
		is_getter := r.read_u8()! != 0
		if name_idx < 0 || name_idx >= ctx.idnt.len {
			return error('(${@FILE_LINE}) FFIS name idx ${name_idx} out of bounds')
		}
		if lib_idx < 0 || lib_idx >= ctx.libs.len {
			return error('(${@FILE_LINE}) FFIS lib idx ${lib_idx} out of bounds')
		}
		if sym_idx < 0 || sym_idx >= ctx.strt.len {
			return error('(${@FILE_LINE}) FFIS sym idx ${sym_idx} out of bounds')
		}
		typ := decode_type(mut r, ctx)!
		sym := bc.FFISymbol{
			name:    ctx.idnt[name_idx]
			type:    typ
			foreign: types.Foreign{
				type:      ctx.libs[lib_idx]
				symbol:    ctx.strt[sym_idx]
				is_getter: is_getter
			}
		}
		out << sym
	}
	return out
}

const c_w_type_max = int(w.Type._end_)
const c_w_ffilib_type_max = int(w.FFILibType._end_)

fn idnt_at(ctx LoadCtx, idx int) !string {
	if idx < 0 || idx >= ctx.idnt.len {
		return error('(${@FILE_LINE}) IDNT idx ${idx} out of bounds (${ctx.idnt.len})')
	}
	return ctx.idnt[idx]
}

fn strt_at(ctx LoadCtx, idx int) !string {
	if idx < 0 || idx >= ctx.strt.len {
		return error('(${@FILE_LINE}) STRT idx ${idx} out of bounds (${ctx.strt.len})')
	}
	return ctx.strt[idx]
}

fn lib_at(ctx LoadCtx, idx int) !types.FFILib {
	if idx < 0 || idx >= ctx.libs.len {
		return error('(${@FILE_LINE}) LIBS idx ${idx} out of bounds (${ctx.libs.len})')
	}
	return ctx.libs[idx]
}

fn w_type_from_int(n int) !w.Type {
	if n < 0 || n > c_w_type_max {
		return error('(${@FILE_LINE}) w.Type ${n} out of range (max ${c_w_type_max})')
	}
	return unsafe { w.Type(n) }
}

fn Type.from_w_type(t w.Type) !Type {
	return match t {
		.void {
			Type.void
		}
		.bool {
			Type.bool
		}
		.i8 {
			Type.i8
		}
		.i16 {
			Type.i16
		}
		.i32 {
			Type.i32
		}
		.int {
			Type.int
		}
		.i64 {
			Type.i64
		}
		.isize {
			Type.isize
		}
		.u8 {
			Type.u8
		}
		.u16 {
			Type.u16
		}
		.u32 {
			Type.u32
		}
		.u64 {
			Type.u64
		}
		.usize {
			Type.usize
		}
		.f32 {
			Type.f32
		}
		.f64 {
			Type.f64
		}
		.char {
			Type.char
		}
		// NOTE: please keep this exhaustive so adding a new `bc.ValueType` variants will get noticed
		.unknown, .untyped_bool, .untyped_int, .untyped_rune, .untyped_float, .string,
		.array_dynamic, .array_fixed, .map, .struct, .alias, .enum, .function, .ffi_lib, ._end_ {
			return error('(${@FILE_LINE}) unexpected "${t}" from W type')
		}
	}
}

fn (t Type) w_type() !w.Type {
	return match t {
		.void {
			w.Type.void
		}
		.bool {
			w.Type.bool
		}
		.i8 {
			w.Type.i8
		}
		.i16 {
			w.Type.i16
		}
		.i32 {
			w.Type.i32
		}
		.int {
			w.Type.int
		}
		.i64 {
			w.Type.i64
		}
		.isize {
			w.Type.isize
		}
		.u8 {
			w.Type.u8
		}
		.u16 {
			w.Type.u16
		}
		.u32 {
			w.Type.u32
		}
		.u64 {
			w.Type.u64
		}
		.usize {
			w.Type.usize
		}
		.f32 {
			w.Type.f32
		}
		.f64 {
			w.Type.f64
		}
		.char {
			w.Type.char
		}
		// NOTE: please keep this exhaustive so adding a new `bc.ValueType` variants will get noticed
		.nil, .rune, .string, .cstring, .array, .fixed_array, .map, .struct, .union, .enum, .alias,
		.fn, .ffi_symbol, .ffi_lib {
			return error('(${@FILE_LINE}) unexpected "${t}" to W type')
		}
	}
}

fn w_ffilib_type_from_int(n int) !w.FFILibType {
	if n < 0 || n > c_w_ffilib_type_max {
		return error('(${@FILE_LINE}) w.FFILibType ${n} out of range (max ${c_w_ffilib_type_max})')
	}
	return unsafe { w.FFILibType(n) }
}

fn decode_type(mut r Reader, ctx LoadCtx) !types.Type {
	refs := r.read_u8()!
	wbc_type := r.read_u8()!
	result := decode_type_body(mut r, ctx, wbc_type, refs)!
	return result.with_refs(refs)
}

fn decode_type_body(mut r Reader, ctx LoadCtx, raw u8, refs u8) !types.Type {
	wbc_type := unsafe { Type(raw) }
	match wbc_type {
		.nil {
			return types.Type(types.Nil{
				refs: refs
			})
		}
		.void {
			return types.Type(types.Void{
				refs: refs
			})
		}
		.string {
			return types.Type(types.String{
				refs: refs
			})
		}
		.rune {
			return types.Type(types.Rune{
				refs: refs
			})
		}
		.bool, .i8, .i16, .i32, .int, .i64, .isize, .u8, .u16, .u32, .u64, .usize, .f32, .f64,
		.char {
			wt := wbc_type.w_type() or {
				return error('(${@FILE_LINE}) decode_type_body: kind ${wbc_type}: ${err.msg()}')
			}
			return types.Type(types.Primitive{
				type: wt
				refs: refs
			})
		}
		.array {
			vt := decode_type(mut r, ctx)!
			return types.Type(types.Array{
				value_type: vt
				refs:       refs
			})
		}
		.fixed_array {
			ln := int(r.read_varint()!)
			vt := decode_type(mut r, ctx)!
			return types.Type(types.FixedArray{
				value_type: vt
				len:        ln
				refs:       refs
			})
		}
		.map {
			kt := decode_type(mut r, ctx)!
			vt := decode_type(mut r, ctx)!
			return types.Type(types.Map{
				key_type:   kt
				value_type: vt
				refs:       refs
			})
		}
		.struct {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			scope_id := idnt_at(ctx, int(r.read_varint()!))!
			is_foreign := r.read_u8()! != 0
			nfields := int(r.read_varint()!)
			mut fields := []types.Field{cap: nfields}
			for _ in 0 .. nfields {
				fidx := int(r.read_varint()!)
				field_ident := idnt_at(ctx, fidx)!
				ft := decode_type(mut r, ctx)!
				fields << types.Field{
					ident: field_ident
					type:  ft
				}
			}
			return types.Type(types.Struct{
				ident:      ident
				scope_id:   scope_id
				is_foreign: is_foreign
				fields:     fields
				refs:       refs
			})
		}
		.union {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			scope_id := idnt_at(ctx, int(r.read_varint()!))!
			is_foreign := r.read_u8()! != 0
			nfields := int(r.read_varint()!)
			mut fields := []types.Field{cap: nfields}
			for _ in 0 .. nfields {
				fidx := int(r.read_varint()!)
				field_ident := idnt_at(ctx, fidx)!
				ft := decode_type(mut r, ctx)!
				fields << types.Field{
					ident: field_ident
					type:  ft
				}
			}
			return types.Type(types.Union{
				ident:      ident
				scope_id:   scope_id
				is_foreign: is_foreign
				fields:     fields
				refs:       refs
			})
		}
		.enum {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			scope_id := idnt_at(ctx, int(r.read_varint()!))!
			as_type := int(r.read_varint()!)
			as_w_type := w_type_from_int(as_type)!
			nfields := int(r.read_varint()!)
			mut fields := []types.EnumField{cap: nfields}
			for _ in 0 .. nfields {
				fidx := int(r.read_varint()!)
				field_ident := idnt_at(ctx, fidx)!
				val := i64_from_u64(r.read_u64()!)
				fields << types.EnumField{
					ident: field_ident
					value: val
				}
			}
			return types.Type(types.Enum{
				ident:    ident
				scope_id: scope_id
				as_type:  as_w_type
				fields:   fields
				refs:     refs
			})
		}
		.alias {
			ident_idx := int(r.read_varint()!)
			ident := idnt_at(ctx, ident_idx)!
			tt := decode_type(mut r, ctx)!
			return types.Type(types.Alias{
				ident:       ident
				target_type: tt
				refs:        refs
			})
		}
		.fn {
			nparams := int(r.read_varint()!)
			mut params := []types.Parameter{cap: nparams}
			for _ in 0 .. nparams {
				pidx := int(r.read_varint()!)
				param_ident := idnt_at(ctx, pidx)!
				pt := decode_type(mut r, ctx)!
				params << types.Parameter{
					ident: param_ident
					type:  pt
				}
			}
			has_rt := r.read_u8()!
			mut rt := ?types.Type(none)
			if has_rt != 0 {
				rt = decode_type(mut r, ctx)!
			}
			has_foreign := r.read_u8()!
			mut foreign := ?types.Foreign(none)
			if has_foreign != 0 {
				lib_idx := int(r.read_varint()!)
				lib := lib_at(ctx, lib_idx)!
				sym_idx := int(r.read_varint()!)
				symbol := strt_at(ctx, sym_idx)!
				ig := r.read_u8()! != 0
				foreign = types.Foreign{
					type:      lib
					symbol:    symbol
					is_getter: ig
				}
			}
			return types.Type(types.FnType{
				params:      params
				return_type: types.opt_type(rt)
				foreign:     types.opt_foreign(foreign)
				refs:        refs
			})
		}
		.ffi_lib {
			lib_idx := int(r.read_varint()!)
			lib := lib_at(ctx, lib_idx)!
			return types.Type(types.FFILib{
				lib:  lib.lib
				type: lib.type
				refs: refs
			})
		}
		.cstring, .ffi_symbol {
			return error('(${@FILE_LINE}) decode_type_body: kind ${wbc_type} is not valid in a type (raw 0x${raw.hex()})')
		}
	}
	return error('(${@FILE_LINE}) unknown type 0x${raw.hex()}')
}

struct Reader {
mut:
	buf []u8
	pos int
}

fn (mut r Reader) read_u8() !u8 {
	if r.pos >= r.buf.len {
		return error('read_u8: EOF at pos ${r.pos}')
	}
	b := r.buf[r.pos]
	r.pos++
	return b
}

fn (mut r Reader) read_u16() !u16 {
	hi := u16(r.read_u8()!)
	lo := u16(r.read_u8()!)
	return (hi << 8) | lo
}

fn (mut r Reader) read_u32() !u32 {
	a := u32(r.read_u8()!)
	b := u32(r.read_u8()!)
	c := u32(r.read_u8()!)
	d := u32(r.read_u8()!)
	return (a << 24) | (b << 16) | (c << 8) | d
}

fn (mut r Reader) read_u64() !u64 {
	mut v := u64(0)
	for _ in 0 .. 8 {
		b := r.read_u8()!
		v = (v << 8) | u64(b)
	}
	return v
}

fn (mut r Reader) read_varint() !u64 {
	mut result := u64(0)
	mut shift := u32(0)
	for _ in 0 .. c_varint_max_bytes {
		b := r.read_u8()!
		result |= u64(b & c_varint_payload_mask) << shift
		if b & c_varint_cont_bit == 0 {
			return result
		}
		shift += c_varint_payload_bits
	}
	return error('varint too long')
}

fn (mut r Reader) read_bytes(n int) !WByteCode {
	if r.pos + n > r.buf.len {
		return error('read_bytes: EOF (need ${n} from ${r.pos}, have ${r.buf.len})')
	}
	out := r.buf[r.pos..r.pos + n].clone()
	r.pos += n
	return out
}

fn (mut out WByteCode) write_u16(v u16) {
	out << u8((v >> 8) & 0xff)
	out << u8(v & 0xff)
}

fn (mut out WByteCode) write_u32(v u32) {
	out << u8((v >> 24) & 0xff)
	out << u8((v >> 16) & 0xff)
	out << u8((v >> 8) & 0xff)
	out << u8(v & 0xff)
}

fn (mut out WByteCode) write_u64(v u64) {
	out << u8((v >> 56) & 0xff)
	out << u8((v >> 48) & 0xff)
	out << u8((v >> 40) & 0xff)
	out << u8((v >> 32) & 0xff)
	out << u8((v >> 24) & 0xff)
	out << u8((v >> 16) & 0xff)
	out << u8((v >> 8) & 0xff)
	out << u8(v & 0xff)
}

fn (mut out WByteCode) write_i8(v i8) {
	out << u8(v)
}

fn (mut out WByteCode) write_i16(v i16) {
	out.write_u16(u16(v))
}

fn (mut out WByteCode) write_i32(v i32) {
	out.write_u32(u32(v))
}

fn (mut out WByteCode) write_i64(v i64) {
	out.write_u64(u64(v))
}

fn (mut out WByteCode) write_varint(v u64) {
	mut x := v
	for {
		mut b := u8(x & c_varint_payload_mask)
		x >>= c_varint_payload_bits
		if x != 0 {
			b |= c_varint_cont_bit
			out << b
		} else {
			out << b
			break
		}
	}
}

fn i64_from_u64(u u64) i64 {
	return i64(u)
}

fn f32_to_bits(f f32) u32 {
	return unsafe { *(&u32(&f)) }
}

fn f32_from_bits(u u32) f32 {
	return unsafe { *(&f32(&u)) }
}

fn f64_to_bits(f f64) u64 {
	return unsafe { *(&u64(&f)) }
}

fn f64_from_bits(u u64) f64 {
	return unsafe { *(&f64(&u)) }
}
