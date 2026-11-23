// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.ast
$import w.facts
$import w.ir
$import w.types
c_wasm_page :: 65536 // bytes of a memory page
c_wasm_stack_size :: 8388608 // bytes of stack for frame slots
c_wasm_data_base :: 1024 // address of program data, memory below it is not used
c_wasm_state_size :: 256 // bytes of zeroed memory for `builtin.WasiState`

// wasm code generator makes a WASI preview1 module of the IR. Each IR register is a local, an `i64` for general
// purpose registers. Frame slots are in a stack in memory, and global `__sp` contains its top.
// A fn value is the address of a cell with a table index and a closure environment. A call of a fn value passes the
// environment in global `__env`. A program calls C fns that are WASI imports, `c_wasm_intrinsics` or fns of
// `builtin/wasi.w`.
//
// Memory contains program data at `c_wasm_data_base`, then globals, fn cells, `builtin.WasiState`, stack and heap.

// WebAssembly value types.
c_wt_i32 :: u8(0x7f)
c_wt_i64 :: u8(0x7e)
c_wt_f32 :: u8(0x7d)
c_wt_f64 :: u8(0x7c)

// WasmBuf is a buffer of encoded WebAssembly bytes.
struct WasmBuf {
	b []u8
}

fn new_wasm_buf(al mem.Allocator) WasmBuf {
	return WasmBuf{
		b: []u8{cap: 256, @allocator: al}
	}
}

fn (w &WasmBuf) byte(x int) {
	w.b << u8(x & 0xff)
}

// uleb emits `x` as unsigned LEB128.
fn (w &WasmBuf) uleb(x u64) {
	v := x
	for {
		b := int(v & 0x7f)
		v >>= 7
		if v == 0 {
			w.byte(b)
			return
		}
		w.byte(b | 0x80)
	}
}

// sleb emits `x` as signed LEB128.
fn (w &WasmBuf) sleb(x i64) {
	v := x
	for {
		b := int(v & 0x7f)
		v >>= 7
		if (v == 0 && b & 0x40 == 0) || (v == -1 && b & 0x40 != 0) {
			w.byte(b)
			return
		}
		w.byte(b | 0x80)
	}
}

fn (w &WasmBuf) bytes(x []u8) {
	for c in x {
		w.b << c
	}
}

fn (w &WasmBuf) name(s string) {
	w.uleb(u64(s.len))
	for i in 0..int(s.len) {
		w.b << s.str[i]
	}
}

fn (w &WasmBuf) section(id int, content &WasmBuf) {
	w.byte(id)
	w.uleb(u64(content.b.len))
	w.bytes(content.b)
}

fn wasm_vt(kind ir.ArgKind) u8 {
	return match kind {
		.f32 { c_wt_f32 }
		.f64 { c_wt_f64 }
		.mem { c_wt_i32 }
		else { c_wt_i64 }
	}
}

fn class_vt(c ir.RegClass) u8 {
	return match c {
		.gp { c_wt_i64 }
		.f32 { c_wt_f32 }
		.f64 { c_wt_f64 }
	}
}

// WScope is a `block` or `loop` of a fn.
struct WScope {
	is_loop      bool
	label        int
	open_before  int // index of instruction that scope opens before
	close_before int // index of instruction that scope closes before
}

struct WasmImport {
	sym string
	sig int
}

// WasmGen generates a WebAssembly module from IR fns of an `ir.IRGen`.
struct WasmGen {
	g            &ir.IRGen = nil
	al           mem.Allocator
	sigs         [][]u8 // encoded fn types
	sig_index    #[string]int
	imports      []WasmImport
	import_index #[string]int
	fn_wasm      []int // WebAssembly fn index of each IR fn, `-1` if not compiled
	globals_base int
	cells_base   int
	state_base   int
	stack_top    int
	heap_base    int
	// state of fn that `gen` compiles
	body         WasmBuf
	fp_local     int
	sret_local   int
	tmp_local    int
	reg_base     int
	slot_offs    []int
	frame        int
	label_pos    []int
	scopes       []WScope
	stack        []int // indexes of the open scopes
}

// sig returns index of fn type with `params` and `results`. It adds the type if it is new.
fn (wg &WasmGen) sig(params []u8, results []u8) int {
	enc := new_wasm_buf(wg.al)
	enc.byte(0x60)
	enc.uleb(u64(params.len))
	enc.bytes(params)
	enc.uleb(u64(results.len))
	enc.bytes(results)
	key := string{
		str: enc.b.data
		len: u32(enc.b.len)
	}.clone(wg.al)
	if i := wg.sig_index[key] {
		return i
	}
	wg.sigs << enc.b
	wg.sig_index[key] = wg.sigs.len - 1
	return wg.sigs.len - 1
}

fn (wg &WasmGen) results_of(kind ir.ArgKind) []u8 {
	res := []u8{@allocator: wg.al}
	if kind == .gp || kind == .f32 || kind == .f64 {
		res << wasm_vt(kind)
	}
	return res
}

// fn_sig returns index of fn type of IR fn `f`. A fn that returns an aggregate gets its result address first.
fn (wg &WasmGen) fn_sig(f &ir.Func) int {
	params := []u8{@allocator: wg.al}
	if f.ret_kind == .mem {
		params << c_wt_i32
	}
	for p in f.params {
		params << wasm_vt(p.kind)
	}
	return wg.sig(params, wg.results_of(f.ret_kind))
}

fn (wg &WasmGen) call_sig(c &ir.Call) int {
	params := []u8{@allocator: wg.al}
	if c.ret_kind == .mem {
		params << c_wt_i32
	}
	for arg in c.args {
		params << wasm_vt(arg.kind)
	}
	return wg.sig(params, wg.results_of(c.ret_kind))
}

// import_sig returns index of fn type of WASI import that `c` calls. Integers are 32-bit if not `is_64bit`.
fn (wg &WasmGen) import_sig(c &ir.Call) int {
	params := []u8{@allocator: wg.al}
	for arg in c.args {
		params << if arg.kind == .gp && !arg.is_64bit { c_wt_i32 } else { wasm_vt(arg.kind) }
	}
	results := []u8{@allocator: wg.al}
	if c.ret_kind == .gp {
		results << c_wt_i32
	} else if c.ret_kind == .f32 || c.ret_kind == .f64 {
		results << wasm_vt(c.ret_kind)
	}
	return wg.sig(params, results)
}

fn (wg &WasmGen) op(x int) {
	wg.body.byte(x)
}

fn (wg &WasmGen) lget(i int) {
	wg.op(0x20)
	wg.body.uleb(u64(i))
}

fn (wg &WasmGen) lset(i int) {
	wg.op(0x21)
	wg.body.uleb(u64(i))
}

fn (wg &WasmGen) i32c(v i64) {
	wg.op(0x41)
	wg.body.sleb(v)
}

fn (wg &WasmGen) i64c(v i64) {
	wg.op(0x42)
	wg.body.sleb(v)
}

// fc emits instruction `sub` with prefix `0xfc`.
fn (wg &WasmGen) fc(sub int) {
	wg.op(0xfc)
	wg.body.uleb(u64(sub))
}

fn (wg &WasmGen) reg(r int) int {
	return wg.reg_base + r
}

// addr pushes general purpose register `r` as an `i32` address.
fn (wg &WasmGen) addr(r int) {
	wg.lget(wg.reg(r))
	wg.op(0xa7) // i32.wrap_i64
}

// mem_addr pushes address for a load or store at `base + off`. It returns offset for `memarg`, `0` if the
// pushed address contains `off`.
fn (wg &WasmGen) mem_addr(base int, off i64) int {
	wg.addr(base)
	if off < 0 || off > 0x7fffffff {
		wg.i32c(off)
		wg.op(0x6a) // i32.add
		return 0
	}
	return int(off)
}

fn (wg &WasmGen) memarg(op int, off int) {
	wg.op(op)
	wg.body.uleb(0)
	wg.body.uleb(u64(off))
}

fn (wg &WasmGen) slot_addr(slot int, off i64) {
	wg.lget(wg.fp_local)
	wg.i32c(i64(wg.slot_offs[slot]) + off)
	wg.op(0x6a) // i32.add
}

fn (wg &WasmGen) epilogue() {
	wg.lget(wg.fp_local)
	wg.i32c(wg.frame)
	wg.op(0x6a) // i32.add
	wg.op(0x24) // global.set __sp
	wg.body.uleb(0)
}

// scopes_of returns nested `block`s and `loop`s of `f`, outer scopes first. A label of a forward jump ends a
// `block`, a label of a back jump starts a `loop`.
fn (wg &WasmGen) scopes_of(f &ir.Func) ![]WScope {
	al := wg.al
	n := f.label_n + 2
	pos := []int{len: n, init: -1, @allocator: al}
	for i, inst in f.insts {
		if inst.op == .label {
			pos[inst.aux] = i
		}
	}
	first_fwd := []int{len: n, init: -1, @allocator: al}
	last_back := []int{len: n, init: -1, @allocator: al}
	for i, inst in f.insts {
		if inst.op != .jmp && inst.op != .jz && inst.op != .jnz {
			continue
		}
		l := inst.aux
		if pos[l] > i {
			if first_fwd[l] < 0 {
				first_fwd[l] = i
			}
		} else if i > last_back[l] {
			last_back[l] = i
		}
	}
	scopes := []WScope{@allocator: al}
	for l in 0..n {
		if first_fwd[l] >= 0 {
			scopes << WScope{
				label:        l
				open_before:  first_fwd[l]
				close_before: pos[l]
			}
		}
		if last_back[l] >= 0 {
			scopes << WScope{
				is_loop:      true
				label:        l
				open_before:  pos[l]
				close_before: last_back[l] + 1
			}
		}
	}
	// `block` starts earlier and a `loop` ends later until all scopes nest
	changed := true
	for changed {
		changed = false
		for i in 0..scopes.len {
			for j in 0..scopes.len {
				a := scopes[i]
				b := scopes[j]
				if !(a.open_before < b.open_before && b.open_before < a.close_before && a.close_before < b.close_before) {
					continue
				}
				if !b.is_loop {
					scopes[j].open_before = a.open_before
				} else if a.is_loop {
					scopes[i].close_before = b.close_before
				} else {
					return error('wasm: fn `${f.name}` jumps into a loop'@error)
				}
				changed = true
			}
		}
	}
	// outer scope opens first: the one that closes later, a `block` before a `loop`
	for i in 1..scopes.len {
		x := scopes[i]
		k := i - 1
		for k >= 0 && wscope_after(scopes[k], x) {
			scopes[k + 1] = scopes[k]
			k--
		}
		scopes[k + 1] = x
	}
	return scopes
}

// wscope_after returns `true` if scope `a` opens after `b`.
fn wscope_after(a WScope, b WScope) bool {
	if a.open_before != b.open_before {
		return a.open_before > b.open_before
	}
	if a.close_before != b.close_before {
		return a.close_before < b.close_before
	}
	return a.is_loop && !b.is_loop
}

// depth returns branch depth of `loop` of `label` if `back`, else of `block` of `label`.
fn (wg &WasmGen) depth(label int, back bool) int {
	for k := wg.stack.len - 1; k >= 0; k-- {
		s := wg.scopes[wg.stack[k]]
		if s.label == label && s.is_loop == back {
			return wg.stack.len - 1 - k
		}
	}
	return 0
}

fn (wg &WasmGen) gen(f &ir.Func) ![]u8 {
	al := wg.al
	$if !@d.jit_no_regalloc {
		ir.promote_slots(f)
	}
	nparams := (if f.ret_kind == .mem { 1 } else { 0 }) + f.params.len
	wg.fp_local = nparams
	wg.sret_local = nparams + 1
	wg.tmp_local = nparams + 2
	wg.reg_base = nparams + 3
	off := 0
	wg.slot_offs = []int{len: f.slots.len, @allocator: al}
	for i, s in f.slots {
		off = ir.align_up(off, if s.align > 8 { 8 } else { s.align })
		wg.slot_offs[i] = off
		off += s.size
	}
	wg.frame = ir.align_up(off, 16)
	wg.label_pos = []int{len: f.label_n + 2, init: -1, @allocator: al}
	for i, inst in f.insts {
		if inst.op == .label {
			wg.label_pos[inst.aux] = i
		}
	}
	wg.scopes = wg.scopes_of(f)!
	wg.stack = []int{@allocator: al}
	wg.body = new_wasm_buf(al)
	// locals are `fp`, the result address and a scratch address, then the IR registers in runs of one type
	runs := new_wasm_buf(al)
	nruns := 1
	runs.uleb(3)
	runs.byte(c_wt_i32)
	k := 0
	for k < f.classes.len {
		vt := class_vt(f.classes[k])
		e := k
		for e < f.classes.len && class_vt(f.classes[e]) == vt {
			e++
		}
		runs.uleb(u64(e - k))
		runs.byte(vt)
		nruns++
		k = e
	}
	wg.body.uleb(u64(nruns))
	wg.body.bytes(runs.b)
	wg.prologue(f)
	next := 0
	for i in 0..f.insts.len + 1 {
		for wg.stack.len > 0 && wg.scopes[wg.stack[wg.stack.len - 1]].close_before == i {
			wg.op(0x0b) // end
			wg.stack.pop()
		}
		if i == f.insts.len {
			break
		}
		for next < wg.scopes.len && wg.scopes[next].open_before == i {
			wg.op(if wg.scopes[next].is_loop { 0x03 } else { 0x02 })
			wg.op(0x40)
			wg.stack << next
			next++
		}
		wg.inst(f, f.insts[i], i)
	}
	if f.ret_kind == .gp || f.ret_kind == .f32 || f.ret_kind == .f64 {
		wg.op(0x00) // unreachable
	} else {
		wg.epilogue()
	}
	wg.op(0x0b) // end
	return wg.body.b
}

// prologue makes frame of `f` in stack. It moves parameters to their registers and slots.
fn (wg &WasmGen) prologue(f &ir.Func) {
	wg.op(0x23) // global.get __sp
	wg.body.uleb(0)
	wg.i32c(wg.frame)
	wg.op(0x6b) // i32.sub
	wg.op(0x22) // local.tee fp
	wg.body.uleb(u64(wg.fp_local))
	wg.op(0x24) // global.set __sp
	wg.body.uleb(0)
	first := 0
	if f.ret_kind == .mem {
		wg.lget(0)
		wg.lset(wg.sret_local)
		first = 1
	}
	if f.env_reg >= 0 {
		wg.op(0x23) // global.get __env
		wg.body.uleb(1)
		wg.op(0xad) // i64.extend_i32_u
		wg.lset(wg.reg(f.env_reg))
	} else if f.env_slot >= 0 {
		wg.slot_addr(f.env_slot, 0)
		wg.op(0x23) // global.get __env
		wg.body.uleb(1)
		wg.memarg(0x36, 0) // i32.store
	}
	for i, p in f.params {
		pi := first + i
		if p.kind == .mem {
			wg.slot_addr(p.slot, 0)
			wg.lget(pi)
			wg.i32c(p.agg.size)
			wg.fc(10) // memory.copy
			wg.op(0)
			wg.op(0)
			continue
		}
		if p.reg >= 0 {
			wg.lget(pi)
			wg.lset(wg.reg(p.reg))
			continue
		}
		wg.slot_addr(p.slot, 0)
		wg.lget(pi)
		wg.memarg(match p.kind {
			.f32 { 0x38 }
			.f64 { 0x39 }
			else { 0x37 }
		}, 0)
	}
}

fn (wg &WasmGen) inst(f &ir.Func, i ir.Inst, at int) {
	d := i.dst
	match i.op {
		.nop, .label {}
		.iconst {
			wg.i64c(i.imm)
			wg.lset(wg.reg(d))
		}
		.fconst {
			if f.classes[d] == .f32 {
				wg.op(0x43)
				for k in 0..4 {
					wg.op(int((u64(i.imm) >> u64(8 * k)) & 0xff))
				}
			} else {
				wg.op(0x44)
				for k in 0..8 {
					wg.op(int((u64(i.imm) >> u64(8 * k)) & 0xff))
				}
			}
			wg.lset(wg.reg(d))
		}
		.mov {
			wg.lget(wg.reg(i.a))
			wg.lset(wg.reg(d))
		}
		.slot_addr {
			wg.slot_addr(i.aux, i.imm)
			wg.op(0xad) // i64.extend_i32_u
			wg.lset(wg.reg(d))
		}
		.data_addr, .global_addr, .fn_addr {
			base := match i.op {
				.data_addr { c_wasm_data_base + int(i.imm) }
				.global_addr { wg.globals_base + int(i.imm) }
				else { wg.cells_base + 8 * i.aux }
			}
			wg.i64c(base)
			wg.lset(wg.reg(d))
		}
		.add, .sub, .mul, .sdiv, .udiv, .srem, .urem, .and, .or, .xor, .shl, .shr, .sar {
			wg.lget(wg.reg(i.a))
			wg.lget(wg.reg(i.b))
			wg.op(match i.op {
				.add { 0x7c }
				.sub { 0x7d }
				.mul { 0x7e }
				.sdiv { 0x7f }
				.udiv { 0x80 }
				.srem { 0x81 }
				.urem { 0x82 }
				.and { 0x83 }
				.or { 0x84 }
				.xor { 0x85 }
				.shl { 0x86 }
				.sar { 0x87 }
				else { 0x88 }
			})
			wg.lset(wg.reg(d))
		}
		.neg {
			wg.i64c(0)
			wg.lget(wg.reg(i.a))
			wg.op(0x7d) // i64.sub
			wg.lset(wg.reg(d))
		}
		.not {
			wg.lget(wg.reg(i.a))
			wg.i64c(-1)
			wg.op(0x85) // i64.xor
			wg.lset(wg.reg(d))
		}
		.sext {
			wg.lget(wg.reg(i.a))
			if i.aux == 1 {
				wg.op(0xc2) // i64.extend8_s
			} else if i.aux == 2 {
				wg.op(0xc3) // i64.extend16_s
			} else if i.aux == 4 {
				wg.op(0xc4) // i64.extend32_s
			}
			wg.lset(wg.reg(d))
		}
		.zext {
			wg.lget(wg.reg(i.a))
			if i.aux < 8 {
				wg.i64c(i64((u64(1) << u64(8 * i.aux)) - 1))
				wg.op(0x83) // i64.and
			}
			wg.lset(wg.reg(d))
		}
		.setcc {
			wg.lget(wg.reg(i.a))
			wg.lget(wg.reg(i.b))
			wg.op(match ir.Cond(i.aux) {
				.eq { 0x51 }
				.ne { 0x52 }
				.lt { 0x53 }
				.ult { 0x54 }
				.gt { 0x55 }
				.ugt { 0x56 }
				.le { 0x57 }
				.ule { 0x58 }
				.ge { 0x59 }
				.uge { 0x5a }
			})
			wg.op(0xad) // i64.extend_i32_u
			wg.lset(wg.reg(d))
		}
		.fadd, .fsub, .fmul, .fdiv {
			is_f32 := f.classes[i.a] == .f32
			wg.lget(wg.reg(i.a))
			wg.lget(wg.reg(i.b))
			x := match i.op {
				.fadd { 0x92 }
				.fsub { 0x93 }
				.fmul { 0x94 }
				else { 0x95 }
			}
			wg.op(if is_f32 { x } else { x + 0x0e })
			wg.lset(wg.reg(d))
		}
		.fneg {
			wg.lget(wg.reg(i.a))
			wg.op(if f.classes[i.a] == .f32 { 0x8c } else { 0x9a })
			wg.lset(wg.reg(d))
		}
		.fsetcc {
			wg.lget(wg.reg(i.a))
			wg.lget(wg.reg(i.b))
			x := match ir.Cond(i.aux) {
				.eq { 0x5b }
				.ne { 0x5c }
				.lt, .ult { 0x5d }
				.gt, .ugt { 0x5e }
				.le, .ule { 0x5f }
				else { 0x60 }
			}
			wg.op(if f.classes[i.a] == .f32 { x } else { x + 6 })
			wg.op(0xad) // i64.extend_i32_u
			wg.lset(wg.reg(d))
		}
		.i2f, .u2f {
			wg.lget(wg.reg(i.a))
			x := if f.classes[d] == .f32 { 0xb4 } else { 0xb9 }
			wg.op(if i.op == .u2f { x + 1 } else { x })
			wg.lset(wg.reg(d))
		}
		.f2i, .f2u {
			wg.lget(wg.reg(i.a))
			x := if f.classes[i.a] == .f32 { 4 } else { 6 }
			wg.fc(if i.op == .f2u { x + 1 } else { x }) // i64.trunc_sat
			wg.lset(wg.reg(d))
		}
		.f2f {
			wg.lget(wg.reg(i.a))
			if f.classes[i.a] != f.classes[d] {
				wg.op(if f.classes[d] == .f64 { 0xbb } else { 0xb6 }) // f64.promote_f32 or f32.demote_f64
			}
			wg.lset(wg.reg(d))
		}
		.bits2f {
			wg.lget(wg.reg(i.a))
			if f.classes[d] == .f64 {
				wg.op(0xbf) // f64.reinterpret_i64
			} else {
				wg.op(0xa7) // i32.wrap_i64
				wg.op(0xbe) // f32.reinterpret_i32
			}
			wg.lset(wg.reg(d))
		}
		.f2bits {
			wg.lget(wg.reg(i.a))
			if f.classes[i.a] == .f64 {
				wg.op(0xbd) // i64.reinterpret_f64
			} else {
				wg.op(0xbc) // i32.reinterpret_f32
				wg.op(0xad) // i64.extend_i32_u
			}
			wg.lset(wg.reg(d))
		}
		.load {
			off := wg.mem_addr(i.a, i.imm)
			op := match f.classes[d] {
				.f32 {
					0x2a
				}
				.f64 {
					0x2b
				}
				.gp {
					// `i64.load8_s` and the narrower loads, signed then unsigned
					if i.aux >= 8 {
						0x29
					} else {
						0x30 + 2 * (i.aux / 2) + (if i.signed { 0 } else { 1 })
					}
				}
			}
			wg.memarg(op, off)
			wg.lset(wg.reg(d))
		}
		.store {
			off := wg.mem_addr(i.a, i.imm)
			wg.lget(wg.reg(i.b))
			op := match f.classes[i.b] {
				.f32 {
					0x38
				}
				.f64 {
					0x39
				}
				.gp {
					match i.aux {
						1 { 0x3c }
						2 { 0x3d }
						4 { 0x3e }
						else { 0x37 }
					}
				}
			}
			wg.memarg(op, off)
		}
		.memcpy {
			wg.addr(i.a)
			wg.addr(i.b)
			wg.i32c(i.imm)
			wg.fc(10) // memory.copy
			wg.op(0)
			wg.op(0)
		}
		.memzero {
			wg.addr(i.a)
			wg.i32c(0)
			wg.i32c(i.imm)
			wg.fc(11) // memory.fill
			wg.op(0)
		}
		.jmp {
			wg.op(0x0c) // br
			wg.body.uleb(u64(wg.depth(i.aux, wg.label_pos[i.aux] <= at)))
		}
		.jz, .jnz {
			wg.lget(wg.reg(i.a))
			wg.op(0x50) // i64.eqz
			if i.op == .jnz {
				wg.op(0x45) // i32.eqz
			}
			wg.op(0x0d) // br_if
			wg.body.uleb(u64(wg.depth(i.aux, wg.label_pos[i.aux] <= at)))
		}
		.call {
			wg.call(&f.calls[i.aux])
		}
		.ret {
			wg.ret(f, i.a)
		}
		.trap {
			wg.op(0x00) // unreachable
		}
	}
}

fn (wg &WasmGen) push_args(c &ir.Call) {
	for arg in c.args {
		if arg.kind == .mem {
			wg.addr(arg.reg)
		} else {
			wg.lget(wg.reg(arg.reg))
		}
	}
}

fn (wg &WasmGen) call(c &ir.Call) {
	match c.kind {
		.direct {
			if c.ret_kind == .mem {
				wg.addr(c.ret_reg)
			}
			wg.push_args(c)
			wg.op(0x10) // call
			wg.body.uleb(u64(wg.fn_wasm[c.fn_index]))
		}
		.indirect {
			// cell of the fn value has the table index and the environment
			wg.addr(c.target_reg)
			wg.op(0x22) // local.tee tmp
			wg.body.uleb(u64(wg.tmp_local))
			wg.memarg(0x28, 4) // i32.load
			wg.op(0x24) // global.set __env
			wg.body.uleb(1)
			if c.ret_kind == .mem {
				wg.addr(c.ret_reg)
			}
			wg.push_args(c)
			wg.lget(wg.tmp_local)
			wg.memarg(0x28, 0) // i32.load
			wg.op(0x11) // call_indirect
			wg.body.uleb(u64(wg.call_sig(c)))
			wg.op(0)
		}
		.extern {
			if c.lib == c_wasi_module {
				for arg in c.args {
					if arg.kind == .mem {
						wg.addr(arg.reg)
					} else {
						wg.lget(wg.reg(arg.reg))
						if arg.kind == .gp && !arg.is_64bit {
							wg.op(0xa7) // i32.wrap_i64
						}
					}
				}
				wg.op(0x10) // call
				wg.body.uleb(u64(wg.import_index[c.sym] or { 0 }))
				if c.ret_kind == .gp {
					wg.op(0xac) // i64.extend_i32_s
				}
			} else if !wg.intrinsic(c) {
				// `IRGen.report_missing` reported the missing C fn and exited
				wg.op(0x00) // unreachable
				return
			}
		}
	}
	if c.ret_kind == .gp || c.ret_kind == .f32 || c.ret_kind == .f64 {
		wg.lset(wg.reg(c.ret_reg))
	}
}

// intrinsic emits instructions for C fn of `c` in `c_wasm_intrinsics` and pushes its result. It returns `false` if `c` calls another fn.
fn (wg &WasmGen) intrinsic(c &ir.Call) bool {
	match c.sym {
		'memcpy', 'memmove', 'memset' {
			wg.addr(c.args[0].reg)
			if c.sym == 'memset' {
				wg.addr(c.args[1].reg)
				wg.addr(c.args[2].reg)
				wg.fc(11) // memory.fill
				wg.op(0)
			} else {
				wg.addr(c.args[1].reg)
				wg.addr(c.args[2].reg)
				wg.fc(10) // memory.copy
				wg.op(0)
				wg.op(0)
			}
			if c.ret_kind == .gp {
				wg.lget(wg.reg(c.args[0].reg))
			}
		}
		'__wasm_heap_base' {
			wg.i64c(wg.heap_base)
		}
		'__wasm_state' {
			wg.i64c(wg.state_base)
		}
		'sqrt', 'fabs', 'floor', 'ceil', 'trunc' {
			wg.lget(wg.reg(c.args[0].reg))
			wg.op(match c.sym {
				'sqrt' { 0x9f }
				'fabs' { 0x99 }
				'floor' { 0x9c }
				'ceil' { 0x9b }
				else { 0x9d }
			})
		}
		'sqrtf', 'fabsf', 'floorf', 'ceilf', 'truncf' {
			wg.lget(wg.reg(c.args[0].reg))
			wg.op(match c.sym {
				'sqrtf' { 0x91 }
				'fabsf' { 0x8b }
				'floorf' { 0x8e }
				'ceilf' { 0x8d }
				else { 0x8f }
			})
		}
		'__wasm_memory_size' {
			wg.op(0x3f) // memory.size
			wg.op(0)
			wg.op(0xad) // i64.extend_i32_u
		}
		'__wasm_memory_grow' {
			wg.addr(c.args[0].reg)
			wg.op(0x40) // memory.grow
			wg.op(0)
			wg.op(0xac) // i64.extend_i32_s
		}
		else {
			return false
		}
	}
	return true
}

// ret returns from `f` with value `r`, or with no value if `r` < 0.
fn (wg &WasmGen) ret(f &ir.Func, r int) {
	if r >= 0 && f.ret_kind == .mem {
		wg.lget(wg.sret_local)
		wg.addr(r)
		wg.i32c(f.ret_agg.size)
		wg.fc(10) // memory.copy
		wg.op(0)
		wg.op(0)
	} else if r >= 0 && f.ret_kind != .none {
		wg.lget(wg.reg(r))
	} else if f.ret_kind == .gp {
		wg.i64c(0)
	} else if f.ret_kind == .f32 || f.ret_kind == .f64 {
		wg.i64c(0)
		wg.op(if f.ret_kind == .f32 { 0xb4 } else { 0xb9 }) // convert
	}
	wg.epilogue()
	wg.op(0x0f) // return
}

// gen_module generates IR of program in `g` and returns its WebAssembly module. `out_al` allocates the module.
fn gen_module(g &ir.IRGen, out_al mem.Allocator) ![]u8 {
	entry := g.lower_program()!
	al := g.al
	wg := &WasmGen{
		g:            g
		al:           al
		sigs:         [][]u8{@allocator: al}
		sig_index:    #[string]int{@allocator: al}
		imports:      []WasmImport{@allocator: al}
		import_index: #[string]int{@allocator: al}
		fn_wasm:      []int{len: g.fns.len, init: -1, @allocator: al}
	}
	wg.globals_base = ir.align_up(c_wasm_data_base + g.data.len, 16)
	wg.cells_base = ir.align_up(wg.globals_base + g.globals_size, 16)
	wg.state_base = ir.align_up(wg.cells_base + 8 * g.fns.len, 16)
	wg.stack_top = wg.state_base + c_wasm_state_size + c_wasm_stack_size
	wg.heap_base = wg.stack_top
	// imports come first in the fn index space
	for fe in g.fns {
		if fe.func == nil {
			continue
		}
		for c in fe.func.calls {
			if c.kind == .extern && c.lib == c_wasi_module && c.sym !in wg.import_index {
				wg.imports << WasmImport{
					sym: c.sym
					sig: wg.import_sig(&c)
				}
				wg.import_index[c.sym] = wg.imports.len - 1
			}
		}
	}
	order := []int{@allocator: al}
	for i, fe in g.fns {
		if fe.func != nil {
			wg.fn_wasm[i] = wg.imports.len + order.len
			order << i
		}
	}
	types := []int{@allocator: al}
	bodies := [][]u8{@allocator: al}
	for i in order {
		f := g.fns[i].func
		$if @d.jit_dump {
			eprintln(f.dump())
		}
		types << wg.fn_sig(f)
		bodies << wg.gen(f)!
	}
	start_sig := wg.sig([]u8{@allocator: al}, []u8{@allocator: al})
	start := new_wasm_buf(al)
	start.byte(0) // no locals
	start.byte(0x10) // call
	start.uleb(u64(wg.fn_wasm[entry]))
	start.byte(0x0b)
	types << start_sig
	bodies << start.b
	out := new_wasm_buf(out_al)
	out.bytes([u8(0x00), 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00])
	sec := new_wasm_buf(al)
	sec.uleb(u64(wg.sigs.len))
	for s in wg.sigs {
		sec.bytes(s)
	}
	out.section(1, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(u64(wg.imports.len))
	for imp in wg.imports {
		sec.name(c_wasi_module)
		sec.name(imp.sym)
		sec.byte(0x00)
		sec.uleb(u64(imp.sig))
	}
	out.section(2, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(u64(types.len))
	for t in types {
		sec.uleb(u64(t))
	}
	out.section(3, &sec)
	// table index `i + 1` is the IR fn `i`, `0` is no fn
	sec = new_wasm_buf(al)
	sec.uleb(1)
	sec.byte(0x70)
	sec.byte(0x00)
	sec.uleb(u64(g.fns.len + 1))
	out.section(4, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(1)
	sec.byte(0x00)
	sec.uleb(u64(wg.heap_base / c_wasm_page + 1))
	out.section(5, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(2)
	for init in [2]int{wg.stack_top, 0} {
		sec.byte(c_wt_i32)
		sec.byte(0x01) // mutable
		sec.byte(0x41) // i32.const
		sec.sleb(init)
		sec.byte(0x0b)
	}
	out.section(6, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(2)
	sec.name('memory')
	sec.byte(0x02)
	sec.uleb(0)
	sec.name('_start')
	sec.byte(0x00)
	sec.uleb(u64(wg.imports.len + order.len))
	out.section(7, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(u64(order.len))
	for i in order {
		sec.byte(0x00)
		sec.byte(0x41) // i32.const
		sec.sleb(i + 1)
		sec.byte(0x0b)
		sec.uleb(1)
		sec.uleb(u64(wg.fn_wasm[i]))
	}
	out.section(9, &sec)
	sec = new_wasm_buf(al)
	sec.uleb(u64(bodies.len))
	for b in bodies {
		sec.uleb(u64(b.len))
		sec.bytes(b)
	}
	out.section(10, &sec)
	// data, and the cells of the fns: a table index and no environment
	cells := new_wasm_buf(al)
	for i in 0..g.fns.len {
		v := u32(i + 1)
		for k in 0..4 {
			cells.byte(int((v >> u32(8 * k)) & 0xff))
		}
		for _ in 0..4 {
			cells.byte(0)
		}
	}
	sec = new_wasm_buf(al)
	sec.uleb(2)
	for seg in 0..2 {
		sec.byte(0x00)
		sec.byte(0x41) // i32.const
		sec.sleb(if seg == 0 { c_wasm_data_base } else { wg.cells_base })
		sec.byte(0x0b)
		if seg == 0 {
			sec.uleb(u64(g.data.len))
			sec.bytes(g.data)
		} else {
			sec.uleb(u64(cells.b.len))
			sec.bytes(cells.b)
		}
	}
	out.section(11, &sec)
	return out.b
}

c_wasi_module :: 'wasi_snapshot_preview1' // module name of the WASI preview1 imports
c_wasm_intrinsics :: [17]string{
	// C fns that code generator makes with WebAssembly instructions
	'memcpy',
	'memmove',
	'memset',
	'__wasm_heap_base',
	'__wasm_memory_size',
	'__wasm_memory_grow',
	'__wasm_state',
	'sqrt',
	'sqrtf',
	'fabs',
	'fabsf',
	'floor',
	'floorf',
	'ceil',
	'ceilf',
	'trunc',
	'truncf',
}

@[params]
pub struct CompileConfig {
	allocator mem.Allocator
}

// compile compiles program `code_ast` to a WASI preview1 module. It returns bytes of module.
pub fn compile(code_ast &ast.Ast, code_facts &facts.Facts, config CompileConfig) ![]u8 {
	al := __pick_allocator(config.allocator, context.@allocator)
	ar := mem.make_arena(grow: true, allocator: al)
	res := []u8{}
	msg := ''
	push_context {
		context.@allocator = ar.allocator()
		g := ir.new_irgen(code_ast, code_facts, ar.allocator())
		g.rt_al = al
		g.backend = 'wasm'
		g.resolve_extern = resolve_extern
		g.make_stub = new_stub
		g.free_stub = free_stub
		g.shim_prefix = '__wasi_'
		g.can_spawn = false
		g.can_callback = false
		g.can_call_c_ptr = false
		res = gen_module(g, al) or {
			msg = err.msg().clone(al)
			[]u8{}
		}
	}
	ar.free()
	if msg != '' {
		return error(msg)
	}
	return res
}

// resolve_extern returns `1` if module has C fn `sym`, see `ir.ExternResolver`. The C fns of a module are WASI
// imports, `c_wasm_intrinsics` and fns of `builtin/wasi.w`.
fn resolve_extern(g &ir.IRGen, sym string, foreign types.Foreign) u64 {
	if foreign.lib == c_wasi_module || sym in c_wasm_intrinsics || g.shim(sym) >= 0 {
		return 1
	}
	return g.missing_symbol(sym, 'wasm: C symbol `${sym}` is not available with the `wasm` backend'@(g.al))
}

fn free_stub(g &ir.IRGen, p int, trap int) {
	f := g.f
	env := f.load(.gp, p, 4, 4, false)
	done := f.new_label()
	f.jz(env, done)
	g.extern_call('free', [env], .none)
	f.store(p, 4, f.iconst(0), 4)
	f.store(p, 0, f.load(.gp, trap, 0, 4, false), 4)
	f.label(done)
}

// new_stub returns a new fn value cell with table index of `code` and environment `env`, see `ir.StubMaker`.
fn new_stub(g &ir.IRGen, env int, code int) int {
	f := g.f
	p := g.extern_call('malloc', [f.iconst(8)], .gp)
	f.store(p, 0, f.load(.gp, code, 0, 4, false), 4)
	f.store(p, 4, env, 4)
	return p
}
