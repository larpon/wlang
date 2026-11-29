// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.ir

// The arm64 code generator makes A64 code for Linux. Each IR register without a physical register has an 8 byte
// frame slot, the frame is addressed from `sp`. All calls use the AAPCS64. The closure environment is in `x16`.

// AArch64 registers of the code generator.
c_x8 :: 8 // address of a result in memory
c_x9 :: 9 // scratch, `x9` to `x15` are scratch registers
c_x10 :: 10
c_x11 :: 11
c_x12 :: 12
c_x13 :: 13
c_x14 :: 14
c_x15 :: 15
c_x16 :: 16 // closure environment on entry
c_x17 :: 17 // far address offsets and call targets
c_x29 :: 29 // frame pointer
c_xsp :: 31 // `sp` as base or `add` immediate operand, `xzr` in other operands
c_v16 :: 16 // scratch vector register
c_v17 :: 17 // scratch vector register

c_a64_trap :: u32(0xd43e0000) // `brk #0x3e8`
c_a64_apple :: $if @os.macos || @os.ios { true } $else { false } // `true` for Apple's variant of the AAPCS64

// a64_stub_code returns the instructions of the code stub at `pc` that loads its env and code address from `data`.
fn a64_stub_code(pc u64, data u64) [4]u32 {
	pages := u32((data >> 12) - (pc >> 12))
	return [4]u32{
		u32(0x90000011) | ((pages & 3) << 29) | (((pages >> 2) & 0x7ffff) << 5), // adrp x17, data
		u32(0x91000231) | (u32(data & 0xfff) << 10), // add x17, x17, data & 0xfff
		0xa9404630, // ldp x16, x17, [x17]
		0xd61f0220, // br x17
	}
}

fn a64_rrr(op u32, rd int, rn int, rm int) u32 {
	return op | u32(rm << 16) | u32(rn << 5) | u32(rd)
}

fn a64_rr(op u32, rd int, rn int) u32 {
	return op | u32(rn << 5) | u32(rd)
}

fn a64_imm12(op u32, rd int, rn int, imm int) u32 {
	return op | u32(imm << 10) | u32(rn << 5) | u32(rd)
}

fn a64_bfm(op u32, rd int, rn int, immr int, imms int) u32 {
	return op | u32(immr << 16) | u32(imms << 10) | u32(rn << 5) | u32(rd)
}

// a64_ftype returns the type field of a scalar float instruction.
fn a64_ftype(is_f32 bool) u32 {
	return if is_f32 { u32(0) } else { u32(0x400000) }
}

// a64_mem_op returns the unscaled load or store instruction of `size` bytes to a general purpose register.
fn a64_mem_op(load bool, size int, signed bool) u32 {
	op := match size {
		1 { u32(0x38000000) }
		2 { u32(0x78000000) }
		4 { u32(0xb8000000) }
		else { u32(0xf8000000) }
	}
	if !load {
		return op
	}
	return op | if signed && size < 8 { u32(0x800000) } else { u32(0x400000) }
}

// a64_fmem_op returns the unscaled load or store instruction of a float register.
fn a64_fmem_op(load bool, is_f32 bool) u32 {
	op := if is_f32 { u32(0xbc000000) } else { u32(0xfc000000) }
	return if load { op | 0x400000 } else { op }
}

// a64_is_indirect returns `true` if `agg` is passed as the address of a copy and returned in memory at `x8`.
fn a64_is_indirect(agg ir.AggAbi) bool {
	return agg.hfa == .none && agg.size > 16
}

fn a64_cond(c ir.Cond) int {
	return match c {
		.eq { 0 }
		.ne { 1 }
		.lt { 11 }
		.le { 13 }
		.gt { 12 }
		.ge { 10 }
		.ult { 3 }
		.ule { 9 }
		.ugt { 8 }
		.uge { 2 }
	}
}

// a64_float_cond returns the condition of `c` after `fcmp`. All but `ne` are `false` for an unordered operand.
fn a64_float_cond(c ir.Cond) int {
	return match c {
		.eq { 0 }
		.ne { 1 }
		.lt, .ult { 4 }
		.le, .ule { 9 }
		.gt, .ugt { 12 }
		.ge, .uge { 10 }
	}
}

enum Arm64Where {
	none
	gp // in `n` general purpose registers from `x<reg>`
	fp // in `n` vector registers from `v<reg>`
	stack // at `stack_off` in the stack arguments
}

struct Arm64Place {
	where     Arm64Where
	reg       int
	n         int
	stack_off int
	size      int // bytes of a scalar at `stack_off`
	by_ref    bool // `true` for an aggregate passed as the address of a copy
}

// Arm64Item is an argument or a parameter of a call.
struct Arm64Item {
	kind        ir.ArgKind
	agg         ir.AggAbi
	scalar_size int
	is_variadic bool // `true` for an argument of the `...` of a variadic C fn
}

// Arm64Places is the assignment of the arguments of a call to registers and the stack.
struct Arm64Places {
	places     []Arm64Place
	stack_size int
}

// a64_place returns the AAPCS64 places of the arguments `items`, of Apple's variant if `is_apple`.
fn a64_place(items []Arm64Item, is_apple bool, al mem.Allocator) Arm64Places {
	res := Arm64Places{
		places: []Arm64Place{len: items.len, @allocator: al}
	}
	ngrn := 0
	nsrn := 0
	stack := 0
	for i, it in items {
		agg := it.agg
		if is_apple && it.is_variadic {
			// Apple passes all variadic arguments on the stack, in 8 byte units
			by_ref := it.kind == .mem && agg.size > 16
			is_agg := it.kind == .mem && !by_ref
			res.places[i] = a64_stack_place(&stack, if is_agg { ir.align_up(agg.size, 8) } else { 8 }, if is_agg && agg.align >= 16 { 16 } else { 8 })
			res.places[i].by_ref = by_ref
			continue
		}
		if it.kind == .gp || (it.kind == .mem && a64_is_indirect(agg)) {
			if ngrn < 8 {
				res.places[i] = Arm64Place{
					where: .gp
					reg:   ngrn
					n:     1
				}
				ngrn++
			} else {
				size := if is_apple && it.kind == .gp && it.scalar_size > 0 { it.scalar_size } else { 8 }
				res.places[i] = a64_stack_place(&stack, size, size)
			}
			res.places[i].by_ref = it.kind == .mem
		} else if it.kind == .f32 || it.kind == .f64 || (it.kind == .mem && agg.hfa != .none) {
			n := if it.kind == .mem { agg.hfa_n } else { 1 }
			if nsrn + n <= 8 {
				res.places[i] = Arm64Place{
					where: .fp
					reg:   nsrn
					n:     n
				}
				nsrn += n
			} else {
				nsrn = 8
				esize := if it.kind == .f32 || agg.hfa == .f32 { 4 } else { 8 }
				if is_apple {
					res.places[i] = a64_stack_place(&stack, n * esize, esize)
				} else {
					res.places[i] = a64_stack_place(&stack, ir.align_up(n * esize, 8), 8)
				}
			}
		} else if it.kind == .mem && agg.size > 0 {
			n := (agg.size + 7) / 8
			if agg.align >= 16 {
				ngrn = ir.align_up(ngrn, 2)
			}
			if ngrn + n <= 8 {
				res.places[i] = Arm64Place{
					where: .gp
					reg:   ngrn
					n:     n
				}
				ngrn += n
			} else {
				ngrn = 8
				res.places[i] = a64_stack_place(&stack, 8 * n, if agg.align >= 16 { 16 } else { 8 })
			}
		}
	}
	res.stack_size = ir.align_up(stack, 16)
	return res
}

// a64_stack_place returns the place of `size` bytes aligned to `align` after the stack arguments `stack`. It adds the
// bytes to `stack`.
fn a64_stack_place(stack &int, size int, align int) Arm64Place {
	off := ir.align_up(*stack, align)
	*stack = off + size
	return Arm64Place{
		where:     .stack
		stack_off: off
		size:      size
	}
}

struct Arm64Fixup {
	at       int
	fn_index int
	is_addr  bool // `true` for the `adrp` and `add` of a fn address, else a `bl`
}

struct Arm64Gen {
	out          Asm
	fn_offsets   []int // code offset of each fn, `-1` if not compiled
	fixups       []Arm64Fixup
	data_base    u64
	globals_base u64
	allocator    mem.Allocator
	error_msg    string
	// state of the fn that `gen` compiles
	frame        int // bytes from `sp` to the frame pointer
	reg_offs     []int
	slot_offs    []int
	label_offs   []int
	label_fixups []LabelFixup
	sret_off     int
	copy_off     int // offset of the copies of the aggregates a call passes by reference
	saved        []int // callee saved `x` registers used by the fn
	saved_offs   []int
	fsaved       []int // callee saved `d` registers used by the fn
	fsaved_offs  []int
	classes      []ir.RegClass
	remat        []bool
	consts       []i64
	uses         []int
	phys         []int // `x<n>` or `d<n>` of each IR register, `-1` if none
}

fn (ag &Arm64Gen) emit(x u32) {
	ag.out.w32(x)
}

fn (ag &Arm64Gen) mov_imm(rd int, v i64) {
	bits := u64(v)
	zeros := 0
	ones := 0
	for k in 0..4 {
		half := (bits >> u64(16 * k)) & 0xffff
		if half == 0 {
			zeros++
		} else if half == 0xffff {
			ones++
		}
	}
	// `movn` starts with all bits set, `movz` with all bits clear, `movk` sets the other halfwords
	is_inverted := ones > zeros
	fill := if is_inverted { u64(0xffff) } else { u64(0) }
	first := true
	for k in 0..4 {
		half := (bits >> u64(16 * k)) & 0xffff
		if half == fill {
			continue
		}
		if first {
			op := if is_inverted { u32(0x92800000) } else { u32(0xd2800000) }
			imm := if is_inverted { ~half & 0xffff } else { half }
			ag.emit(op | u32(k << 21) | u32(imm << 5) | u32(rd))
			first = false
		} else {
			ag.emit(u32(0xf2800000) | u32(k << 21) | u32(half << 5) | u32(rd))
		}
	}
	if first {
		ag.emit((if is_inverted { u32(0x92800000) } else { u32(0xd2800000) }) | u32(rd))
	}
}

fn (ag &Arm64Gen) mov_reg(rd int, rm int) {
	if rd != rm {
		ag.emit(a64_rrr(0xaa0003e0, rd, 0, rm)) // orr rd, xzr, rm
	}
}

fn (ag &Arm64Gen) fmov_reg(vd int, vn int) {
	if vd != vn {
		ag.emit(a64_rr(0x1e604000, vd, vn)) // fmov dd, dn
	}
}

// add_imm emits `rd = rn + imm`, `rn` and `rd` can be `sp`. It changes `x17` for a big `imm`.
fn (ag &Arm64Gen) add_imm(rd int, rn int, imm int) {
	if imm >= 0 && imm < 4096 {
		ag.emit(a64_imm12(0x91000000, rd, rn, imm))
	} else if imm < 0 && imm > -4096 {
		ag.emit(a64_imm12(0xd1000000, rd, rn, -imm))
	} else {
		ag.mov_imm(c_x17, i64(imm))
		ag.emit(a64_rrr(0x8b206000, rd, rn, c_x17)) // add rd, rn, x17, uxtx
	}
}

// mem_op emits the unscaled load or store `op` of `size` bytes of `rt` at `[base + off]`. It changes `x17` for a
// far `off`.
fn (ag &Arm64Gen) mem_op(op u32, size int, rt int, base int, off int) {
	if off >= 0 && off % size == 0 && off / size < 4096 {
		ag.emit(a64_imm12(op | 0x01000000, rt, base, off / size))
	} else if off >= -256 && off < 256 {
		ag.emit(op | u32((off & 0x1ff) << 12) | u32(base << 5) | u32(rt))
	} else {
		ag.mov_imm(c_x17, i64(off))
		ag.emit(a64_rrr(op | 0x00206800, rt, base, c_x17)) // [base, x17]
	}
}

fn (ag &Arm64Gen) mem(load bool, size int, signed bool, rt int, base int, off int) {
	ag.mem_op(a64_mem_op(load, size, signed), size, rt, base, off)
}

fn (ag &Arm64Gen) fmem(load bool, is_f32 bool, vt int, base int, off int) {
	ag.mem_op(a64_fmem_op(load, is_f32), if is_f32 { 4 } else { 8 }, vt, base, off)
}

// frame_mem emits the load or store of `size` bytes of `rt` at the frame offset `off`.
fn (ag &Arm64Gen) frame_mem(load bool, size int, rt int, off int) {
	ag.mem(load, size, false, rt, c_xsp, ag.frame + off)
}

fn (ag &Arm64Gen) frame_fmem(load bool, is_f32 bool, vt int, off int) {
	ag.fmem(load, is_f32, vt, c_xsp, ag.frame + off)
}

fn (ag &Arm64Gen) frame_addr(rd int, off int) {
	ag.add_imm(rd, c_xsp, ag.frame + off)
}

fn (ag &Arm64Gen) lsl_imm(rd int, rn int, shift int) {
	ag.emit(a64_bfm(0xd3400000, rd, rn, (64 - shift) & 63, 63 - shift)) // ubfm
}

fn (ag &Arm64Gen) lsr_imm(rd int, rn int, shift int) {
	ag.emit(a64_bfm(0xd3400000, rd, rn, shift, 63)) // ubfm
}

// dreg returns the register that an operation computes the general purpose register `r` in.
fn (ag &Arm64Gen) dreg(r int) int {
	return if ag.phys[r] >= 0 { ag.phys[r] } else { c_x9 }
}

// src returns the register that contains `r`. It loads `r` to `scratch` if `r` has no register.
fn (ag &Arm64Gen) src(r int, scratch int) int {
	if ag.phys[r] >= 0 && ag.classes[r] == .gp {
		return ag.phys[r]
	}
	ag.ld(scratch, r)
	return scratch
}

// ld loads the bits of the IR register `r` into the general purpose register `reg`.
fn (ag &Arm64Gen) ld(reg int, r int) {
	if ag.remat[r] {
		ag.mov_imm(reg, ag.consts[r])
		return
	}
	p := ag.phys[r]
	if p < 0 {
		ag.frame_mem(true, 8, reg, ag.reg_offs[r])
	} else if ag.classes[r] == .gp {
		ag.mov_reg(reg, p)
	} else {
		ag.emit(a64_rr(0x9e660000, reg, p)) // fmov x, d
	}
}

// st stores the general purpose register `reg` to the IR register `r`.
fn (ag &Arm64Gen) st(reg int, r int) {
	p := ag.phys[r]
	if p < 0 {
		ag.frame_mem(false, 8, reg, ag.reg_offs[r])
	} else if ag.classes[r] == .gp {
		ag.mov_reg(p, reg)
	} else {
		ag.emit(a64_rr(0x9e670000, p, reg)) // fmov d, x
	}
}

// fsrc returns the vector register that contains the float `r`. It loads `r` to `scratch` if `r` has no register.
fn (ag &Arm64Gen) fsrc(r int, scratch int) int {
	if ag.phys[r] >= 0 {
		return ag.phys[r]
	}
	ag.frame_fmem(true, ag.classes[r] == .f32, scratch, ag.reg_offs[r])
	return scratch
}

// fdst returns the vector register that an operation computes the float `r` in.
fn (ag &Arm64Gen) fdst(r int) int {
	return if ag.phys[r] >= 0 { ag.phys[r] } else { c_v16 }
}

// fput stores the vector register `v` to the float `r`.
fn (ag &Arm64Gen) fput(r int, v int) {
	p := ag.phys[r]
	if p < 0 {
		ag.frame_fmem(false, ag.classes[r] == .f32, v, ag.reg_offs[r])
	} else {
		ag.fmov_reg(p, v)
	}
}

// load_partial loads `n` bytes, 1 to 8, at `[base + off]` into `reg`. It changes `x15`.
fn (ag &Arm64Gen) load_partial(reg int, base int, off int, n int) {
	if n == 8 || n == 4 || n == 2 || n == 1 {
		ag.mem(true, n, false, reg, base, off)
		return
	}
	// the pieces are loaded from the highest one down
	done := n
	first := true
	for done > 0 {
		piece := if done >= 4 && done % 4 == 0 { 4 } else if done >= 2 && done % 2 == 0 { 2 } else { 1 }
		done -= piece
		if first {
			ag.mem(true, piece, false, reg, base, off + done)
			first = false
		} else {
			ag.lsl_imm(reg, reg, piece * 8)
			ag.mem(true, piece, false, c_x15, base, off + done)
			ag.emit(a64_rrr(0xaa000000, reg, reg, c_x15)) // orr
		}
	}
}

// store_partial stores the low `n` bytes of `reg`, 1 to 8, to `[base + off]`. It changes `x15`.
fn (ag &Arm64Gen) store_partial(reg int, base int, off int, n int) {
	if n == 8 || n == 4 || n == 2 || n == 1 {
		ag.mem(false, n, false, reg, base, off)
		return
	}
	ag.mov_reg(c_x15, reg)
	done := 0
	for done < n {
		piece := if n - done >= 4 { 4 } else if n - done >= 2 { 2 } else { 1 }
		ag.mem(false, piece, false, c_x15, base, off + done)
		ag.lsr_imm(c_x15, c_x15, piece * 8)
		done += piece
	}
}

// copy copies `size` bytes from the address in `src` to the address in `dst`. It changes `x11` to `x14`.
fn (ag &Arm64Gen) copy(dst int, src int, size int) {
	if size <= 128 {
		ag.copy_pieces(dst, src, size)
		return
	}
	ag.mov_reg(c_x11, dst)
	ag.mov_reg(c_x12, src)
	ag.mov_imm(c_x14, i64(size / 8))
	loop := ag.out.code.len
	ag.emit(a64_rr(0xf8408400, c_x13, c_x12)) // ldr x13, [x12], #8
	ag.emit(a64_rr(0xf8008400, c_x13, c_x11)) // str x13, [x11], #8
	ag.emit(a64_imm12(0xf1000000, c_x14, c_x14, 1)) // subs x14, x14, #1
	ag.branch_back(loop, 1)
	ag.copy_pieces(c_x11, c_x12, size % 8)
}

fn (ag &Arm64Gen) copy_pieces(dst int, src int, size int) {
	done := 0
	for done < size {
		n := size - done
		piece := if n >= 8 { 8 } else if n >= 4 { 4 } else if n >= 2 { 2 } else { 1 }
		ag.mem(true, piece, false, c_x13, src, done)
		ag.mem(false, piece, false, c_x13, dst, done)
		done += piece
	}
}

// zero sets `size` bytes at the address in `dst` to `0`. It changes `x11` and `x14`.
fn (ag &Arm64Gen) zero(dst int, size int) {
	base := dst
	start := 0
	if size > 128 {
		ag.mov_reg(c_x11, dst)
		ag.mov_imm(c_x14, i64(size / 8))
		loop := ag.out.code.len
		ag.emit(a64_rr(0xf8008400, c_xsp, c_x11)) // str xzr, [x11], #8
		ag.emit(a64_imm12(0xf1000000, c_x14, c_x14, 1)) // subs x14, x14, #1
		ag.branch_back(loop, 1)
		base = c_x11
		start = size - size % 8
	}
	done := start
	for done < size {
		n := size - done
		piece := if n >= 8 { 8 } else if n >= 4 { 4 } else if n >= 2 { 2 } else { 1 }
		ag.mem(false, piece, false, c_xsp, base, done - start)
		done += piece
	}
}

// branch_back emits the branch to the earlier code offset `to` if the condition `cc` is true.
fn (ag &Arm64Gen) branch_back(to int, cc int) {
	rel := (to - ag.out.code.len) >> 2
	ag.emit(u32(0x54000000) | ((u32(rel) & 0x7ffff) << 5) | u32(cc))
}

// patch_branch points the branch, `cbz`, `cbnz` or `bl` at `at` to the code offset `to`.
fn (ag &Arm64Gen) patch_branch(at int, to int) {
	rel := (to - at) >> 2
	x := ag.out.at32(at)
	if (x & 0x7c000000) == 0x14000000 {
		if rel < -(1 << 25) || rel >= (1 << 25) {
			ag.error_msg = 'jit: the arm64 machine code is too big for a call'
		}
		ag.out.set32(at, (x & 0xfc000000) | (u32(rel) & 0x3ffffff))
		return
	}
	if rel < -(1 << 18) || rel >= (1 << 18) {
		ag.error_msg = 'jit: a fn is too big for an arm64 conditional branch'
	}
	ag.out.set32(at, (x & 0xff00001f) | ((u32(rel) & 0x7ffff) << 5))
}

// jump_to emits the branch to `label` if the condition `cc` is true, always if `cc` < 0.
fn (ag &Arm64Gen) jump_to(label int, cc int) {
	ag.label_fixups << LabelFixup{
		at:    ag.out.code.len
		label: label
	}
	ag.emit(if cc < 0 { u32(0x14000000) } else { u32(0x54000000) | u32(cc) })
}

fn (ag &Arm64Gen) place_call(c &ir.Call) Arm64Places {
	items := []Arm64Item{len: c.args.len, @allocator: ag.allocator}
	for i, arg in c.args {
		items[i] = Arm64Item{
			kind:        arg.kind
			agg:         arg.agg
			scalar_size: arg.scalar_size
			is_variadic: c.fixed_n >= 0 && i >= c.fixed_n
		}
	}
	pl := a64_place(items, c_a64_apple, ag.allocator)
	items.free()
	return pl
}

fn (ag &Arm64Gen) gen(f &ir.Func, fn_index int) {
	al := ag.allocator
	ag.fn_offsets[fn_index] = ag.out.code.len
	$if !@d.jit_no_regalloc {
		ir.promote_slots(f)
	}
	n := f.classes.len
	an := ir.analyze(f, al)
	ag.remat = an.remat
	ag.consts = an.consts
	ag.uses = an.uses
	ag.classes = f.classes
	$if @d.jit_no_regalloc {
		ag.phys = []int{len: n, init: -1, @allocator: al}
	} $else {
		ag.phys = allocate(f, ag.remat, RegPool{
			gp:            [19, 20, 21, 22, 23, 24, 25, 26, 27, 28]
			fp:            [8, 9, 10, 11, 12, 13, 14, 15]
			fp_cross_call: true
		}, []bool{}).phys
	}
	ag.saved = []int{@allocator: al}
	ag.fsaved = []int{@allocator: al}
	for r in 0..n {
		p := ag.phys[r]
		if p < 0 {
			continue
		}
		if f.classes[r] == .gp {
			if p !in ag.saved {
				ag.saved << p
			}
		} else if p !in ag.fsaved {
			ag.fsaved << p
		}
	}
	// below the frame pointer are the slots, the result address, one 8 byte slot per register, the saved registers
	// and the copies of aggregates passed by reference, then the outgoing stack arguments
	off := 0
	ag.slot_offs = []int{len: f.slots.len, @allocator: al}
	for i, s in f.slots {
		off = ir.align_up(off + s.size, if s.align > 16 { 16 } else { s.align })
		ag.slot_offs[i] = -off
	}
	off = ir.align_up(off + 8, 8)
	ag.sret_off = -off
	ag.reg_offs = []int{len: n, @allocator: al}
	for r in 0..n {
		if ag.phys[r] < 0 && !ag.remat[r] {
			off += 8
			ag.reg_offs[r] = -off
		}
	}
	ag.saved_offs = []int{len: ag.saved.len, @allocator: al}
	for i in 0..ag.saved.len {
		off += 8
		ag.saved_offs[i] = -off
	}
	ag.fsaved_offs = []int{len: ag.fsaved.len, @allocator: al}
	for i in 0..ag.fsaved.len {
		off += 8
		ag.fsaved_offs[i] = -off
	}
	copies := 0
	out_args := 0
	for c in f.calls {
		pl := ag.place_call(&c)
		if pl.stack_size > out_args {
			out_args = pl.stack_size
		}
		size := 0
		for i, p in pl.places {
			if p.by_ref {
				size += ir.align_up(c.args[i].agg.size, 16)
			}
		}
		if size > copies {
			copies = size
		}
		pl.places.free()
	}
	off = ir.align_up(off + copies, 16)
	ag.copy_off = -off
	ag.frame = ir.align_up(off + out_args, 16)
	ag.label_offs = []int{len: f.label_n + 2, init: -1, @allocator: al}
	ag.label_fixups = []LabelFixup{@allocator: al}
	ag.emit(0xa9bf7bfd) // stp x29, x30, [sp, #-16]!
	ag.emit(0x910003fd) // mov x29, sp
	if ag.frame >= 1 << 24 {
		ag.error_msg = 'jit: the frame of fn `${f.name}` is too big for arm64'@(al)
	}
	if ag.frame >= 4096 {
		ag.emit(a64_imm12(0xd1400000, c_xsp, c_xsp, (ag.frame >> 12) & 0xfff)) // sub sp, sp, #imm, lsl 12
	}
	if ag.frame & 0xfff != 0 {
		ag.emit(a64_imm12(0xd1000000, c_xsp, c_xsp, ag.frame & 0xfff))
	}
	for i, r in ag.saved {
		ag.frame_mem(false, 8, r, ag.saved_offs[i])
	}
	for i, r in ag.fsaved {
		ag.frame_fmem(false, false, r, ag.fsaved_offs[i])
	}
	ag.prologue(f)
	for k := 0; k < f.insts.len; k++ {
		inst := f.insts[k]
		// compare used by the next branch becomes a compare and a conditional branch
		if inst.op == .setcc && k + 1 < f.insts.len && ag.uses[inst.dst] == 1 {
			next := f.insts[k + 1]
			if (next.op == .jz || next.op == .jnz) && next.a == inst.dst {
				cc := ag.compare(inst.a, inst.b, ir.Cond(inst.aux))
				ag.jump_to(next.aux, if next.op == .jz { cc ^ 1 } else { cc })
				k++
				continue
			}
		}
		ag.inst(f, inst)
	}
	if !f.is_terminated() {
		ag.epilogue()
	}
	for lf in ag.label_fixups {
		ag.patch_branch(lf.at, ag.label_offs[lf.label])
	}
}

fn (ag &Arm64Gen) epilogue() {
	for i, r in ag.saved {
		ag.frame_mem(true, 8, r, ag.saved_offs[i])
	}
	for i, r in ag.fsaved {
		ag.frame_fmem(true, false, r, ag.fsaved_offs[i])
	}
	ag.emit(0x910003bf) // mov sp, x29
	ag.emit(0xa8c17bfd) // ldp x29, x30, [sp], #16
	ag.emit(0xd65f03c0) // ret
}

// prologue stores the incoming parameters of `f` to their registers and slots. The code never changes `x0` to `x8`
// before it stores them.
fn (ag &Arm64Gen) prologue(f &ir.Func) {
	if f.env_reg >= 0 {
		ag.st(c_x16, f.env_reg)
	} else if f.env_slot >= 0 {
		ag.frame_mem(false, 8, c_x16, ag.slot_offs[f.env_slot])
	}
	if f.ret_kind == .mem && a64_is_indirect(f.ret_agg) {
		ag.frame_mem(false, 8, c_x8, ag.sret_off)
	}
	items := []Arm64Item{len: f.params.len, @allocator: ag.allocator}
	for i, p in f.params {
		items[i] = Arm64Item{
			kind:        p.kind
			agg:         p.agg
			scalar_size: p.scalar_size
		}
	}
	pl := a64_place(items, c_a64_apple, ag.allocator)
	for i, p in f.params {
		place := pl.places[i]
		dst := ag.slot_offs[p.slot]
		in_off := 16 + place.stack_off
		match p.kind {
			.gp {
				reg := if place.where == .gp { place.reg } else { c_x9 }
				if place.where == .stack {
					ag.mem(true, place.size, false, c_x9, c_x29, in_off)
				}
				if p.reg >= 0 {
					ag.st(reg, p.reg)
				} else {
					ag.frame_mem(false, 8, reg, dst)
				}
			}
			.f32, .f64 {
				is_f32 := p.kind == .f32
				v := if place.where == .fp { place.reg } else { c_v16 }
				if place.where == .stack {
					ag.fmem(true, is_f32, c_v16, c_x29, in_off)
				}
				if p.reg >= 0 {
					ag.fput(p.reg, v)
				} else {
					ag.frame_fmem(false, is_f32, v, dst)
				}
			}
			.mem {
				agg := p.agg
				if place.by_ref {
					from := if place.where == .gp { place.reg } else { c_x9 }
					if place.where == .stack {
						ag.mem(true, 8, false, c_x9, c_x29, in_off)
					}
					ag.frame_addr(c_x10, dst)
					ag.copy(c_x10, from, agg.size)
				} else if place.where == .gp {
					for k in 0..place.n {
						size := if agg.size - 8 * k < 8 { agg.size - 8 * k } else { 8 }
						ag.store_partial(place.reg + k, c_xsp, ag.frame + dst + 8 * k, size)
					}
				} else if place.where == .fp {
					esize := if agg.hfa == .f32 { 4 } else { 8 }
					for k in 0..place.n {
						ag.frame_fmem(false, agg.hfa == .f32, place.reg + k, dst + k * esize)
					}
				} else if place.where == .stack {
					ag.add_imm(c_x9, c_x29, in_off)
					ag.frame_addr(c_x10, dst)
					ag.copy(c_x10, c_x9, agg.size)
				}
			}
			.none {}
		}
	}
	items.free()
	pl.places.free()
}

fn (ag &Arm64Gen) call(f &ir.Func, c &ir.Call) {
	pl := ag.place_call(c)
	// the copies and the stack arguments go first, they change the scratch registers
	copy_at := ag.copy_off
	for i, arg in c.args {
		place := pl.places[i]
		if place.by_ref {
			from := ag.src(arg.reg, c_x9)
			ag.frame_addr(c_x10, copy_at)
			ag.copy(c_x10, from, arg.agg.size)
			if place.where == .stack {
				ag.mem(false, 8, false, c_x10, c_xsp, place.stack_off)
			}
			copy_at += ir.align_up(arg.agg.size, 16)
			continue
		}
		if place.where != .stack {
			continue
		}
		match arg.kind {
			.gp {
				ag.mem(false, place.size, false, ag.src(arg.reg, c_x9), c_xsp, place.stack_off)
			}
			.f32, .f64 {
				ag.fmem(false, arg.kind == .f32, ag.fsrc(arg.reg, c_v16), c_xsp, place.stack_off)
			}
			.mem {
				from := ag.src(arg.reg, c_x9)
				ag.add_imm(c_x10, c_xsp, place.stack_off)
				ag.copy(c_x10, from, arg.agg.size)
			}
			.none {}
		}
	}
	if c.ret_kind == .mem && a64_is_indirect(c.ret_agg) {
		ag.ld(c_x8, c.ret_reg)
	}
	copy_at = ag.copy_off
	for i, arg in c.args {
		place := pl.places[i]
		if place.by_ref {
			if place.where == .gp {
				ag.frame_addr(place.reg, copy_at)
			}
			copy_at += ir.align_up(arg.agg.size, 16)
			continue
		}
		if place.where == .gp {
			if arg.kind == .gp {
				ag.ld(place.reg, arg.reg)
			} else {
				base := ag.src(arg.reg, c_x9)
				for k in 0..place.n {
					size := if arg.agg.size - 8 * k < 8 { arg.agg.size - 8 * k } else { 8 }
					ag.load_partial(place.reg + k, base, 8 * k, size)
				}
			}
		} else if place.where == .fp {
			if arg.kind == .mem {
				base := ag.src(arg.reg, c_x9)
				esize := if arg.agg.hfa == .f32 { 4 } else { 8 }
				for k in 0..place.n {
					ag.fmem(true, arg.agg.hfa == .f32, place.reg + k, base, k * esize)
				}
			} else if ag.phys[arg.reg] >= 0 {
				ag.fmov_reg(place.reg, ag.phys[arg.reg])
			} else {
				ag.frame_fmem(true, arg.kind == .f32, place.reg, ag.reg_offs[arg.reg])
			}
		}
	}
	match c.kind {
		.direct {
			ag.fixups << Arm64Fixup{
				at:       ag.out.code.len
				fn_index: c.fn_index
			}
			ag.emit(0x94000000) // bl
		}
		.indirect {
			ag.ld(c_x17, c.target_reg)
			ag.emit(a64_rr(0xd63f0000, 0, c_x17)) // blr x17
		}
		.extern {
			ag.mov_imm(c_x17, i64(c.addr))
			ag.emit(a64_rr(0xd63f0000, 0, c_x17)) // blr x17
		}
	}
	match c.ret_kind {
		.gp {
			ag.st(0, c.ret_reg)
		}
		.f32, .f64 {
			ag.fput(c.ret_reg, 0)
		}
		.mem {
			agg := c.ret_agg
			if agg.hfa != .none {
				base := ag.src(c.ret_reg, c_x9)
				esize := if agg.hfa == .f32 { 4 } else { 8 }
				for k in 0..agg.hfa_n {
					ag.fmem(false, agg.hfa == .f32, k, base, k * esize)
				}
			} else if !a64_is_indirect(agg) {
				base := ag.src(c.ret_reg, c_x9)
				for k in 0..(agg.size + 7) / 8 {
					size := if agg.size - 8 * k < 8 { agg.size - 8 * k } else { 8 }
					ag.store_partial(k, base, 8 * k, size)
				}
			}
		}
		.none {}
	}
	pl.places.free()
}

// ret returns from `f` with the value `r`, or with no value if `r` < 0.
fn (ag &Arm64Gen) ret(f &ir.Func, r int) {
	if r >= 0 {
		match f.ret_kind {
			.gp {
				ag.ld(0, r)
			}
			.f32, .f64 {
				if ag.phys[r] >= 0 {
					ag.fmov_reg(0, ag.phys[r])
				} else {
					ag.frame_fmem(true, f.ret_kind == .f32, 0, ag.reg_offs[r])
				}
			}
			.mem {
				agg := f.ret_agg
				base := ag.src(r, c_x9)
				if agg.hfa != .none {
					esize := if agg.hfa == .f32 { 4 } else { 8 }
					for k in 0..agg.hfa_n {
						ag.fmem(true, agg.hfa == .f32, k, base, k * esize)
					}
				} else if a64_is_indirect(agg) {
					ag.frame_mem(true, 8, c_x10, ag.sret_off)
					ag.copy(c_x10, base, agg.size)
				} else {
					for k in 0..(agg.size + 7) / 8 {
						size := if agg.size - 8 * k < 8 { agg.size - 8 * k } else { 8 }
						ag.load_partial(k, base, 8 * k, size)
					}
				}
			}
			.none {}
		}
	}
	ag.epilogue()
}

// compare emits the compare of `x` and `y`. It returns the condition code of `c`.
fn (ag &Arm64Gen) compare(x int, y int, c ir.Cond) int {
	left := ag.src(x, c_x9)
	if ag.remat[y] && ag.consts[y] >= 0 && ag.consts[y] < 4096 {
		ag.emit(a64_imm12(0xf100001f, 0, left, int(ag.consts[y]))) // cmp left, #imm
	} else if ag.remat[y] && ag.consts[y] < 0 && ag.consts[y] > -4096 {
		ag.emit(a64_imm12(0xb100001f, 0, left, int(-ag.consts[y]))) // cmn left, #imm
	} else {
		ag.emit(a64_rrr(0xeb00001f, 0, left, ag.src(y, c_x10))) // cmp left, right
	}
	return a64_cond(c)
}

fn (ag &Arm64Gen) set_flag(cc int, dst int) {
	d := ag.dreg(dst)
	ag.emit(u32(0x9a9f07e0) | u32((cc ^ 1) << 12) | u32(d)) // cset d, cc
	ag.st(d, dst)
}

fn (ag &Arm64Gen) inst(f &ir.Func, i ir.Inst) {
	match i.op {
		.nop {}
		.iconst {
			if !ag.remat[i.dst] {
				d := ag.dreg(i.dst)
				ag.mov_imm(d, i.imm)
				ag.st(d, i.dst)
			}
		}
		.fconst {
			ag.mov_imm(c_x9, i.imm)
			ag.st(c_x9, i.dst)
		}
		.mov {
			if f.classes[i.dst] == .gp {
				d := ag.dreg(i.dst)
				ag.ld(d, i.a)
				ag.st(d, i.dst)
			} else {
				ag.fput(i.dst, ag.fsrc(i.a, c_v16))
			}
		}
		.slot_addr {
			d := ag.dreg(i.dst)
			ag.frame_addr(d, ag.slot_offs[i.aux] + int(i.imm))
			ag.st(d, i.dst)
		}
		.data_addr, .global_addr {
			d := ag.dreg(i.dst)
			base := if i.op == .data_addr { ag.data_base } else { ag.globals_base }
			ag.mov_imm(d, i64(base + u64(i.imm)))
			ag.st(d, i.dst)
		}
		.fn_addr {
			d := ag.dreg(i.dst)
			ag.fixups << Arm64Fixup{
				at:       ag.out.code.len
				fn_index: i.aux
				is_addr:  true
			}
			ag.emit(u32(0x90000000) | u32(d)) // adrp d, page
			ag.emit(a64_imm12(0x91000000, d, d, 0)) // add d, d, #offset
			ag.st(d, i.dst)
		}
		.add, .sub {
			d := ag.dreg(i.dst)
			x := ag.src(i.a, c_x9)
			is_add := i.op == .add
			if ag.remat[i.b] && ag.consts[i.b] > -4096 && ag.consts[i.b] < 4096 {
				imm := ag.consts[i.b]
				op := if (imm >= 0) == is_add { u32(0x91000000) } else { u32(0xd1000000) }
				ag.emit(a64_imm12(op, d, x, int(if imm >= 0 { imm } else { -imm })))
			} else {
				ag.emit(a64_rrr(if is_add { u32(0x8b000000) } else { u32(0xcb000000) }, d, x, ag.src(i.b, c_x10)))
			}
			ag.st(d, i.dst)
		}
		.and, .or, .xor, .mul {
			d := ag.dreg(i.dst)
			x := ag.src(i.a, c_x9)
			op := match i.op {
				.and { u32(0x8a000000) }
				.or { u32(0xaa000000) }
				.xor { u32(0xca000000) }
				else { u32(0x9b007c00) } // madd d, x, y, xzr
			}
			ag.emit(a64_rrr(op, d, x, ag.src(i.b, c_x10)))
			ag.st(d, i.dst)
		}
		.sdiv, .udiv, .srem, .urem {
			x := ag.src(i.a, c_x9)
			y := ag.src(i.b, c_x10)
			// a division by `0` traps like on amd64
			ag.emit(u32(0xb5000040) | u32(y)) // cbnz y, +8
			ag.emit(c_a64_trap)
			is_signed := i.op == .sdiv || i.op == .srem
			is_div := i.op == .sdiv || i.op == .udiv
			d := ag.dreg(i.dst)
			quotient := if is_div { d } else { c_x11 }
			ag.emit(a64_rrr(if is_signed { u32(0x9ac00c00) } else { u32(0x9ac00800) }, quotient, x, y))
			if !is_div {
				ag.emit(u32(0x9b008000) | u32(y << 16) | u32(x << 10) | u32(quotient << 5) | u32(d)) // msub d, q, y, x
			}
			ag.st(d, i.dst)
		}
		.shl, .shr, .sar {
			d := ag.dreg(i.dst)
			x := ag.src(i.a, c_x9)
			if ag.remat[i.b] {
				shift := int(ag.consts[i.b] & 63)
				match i.op {
					.shl { ag.lsl_imm(d, x, shift) }
					.shr { ag.lsr_imm(d, x, shift) }
					else { ag.emit(a64_bfm(0x93400000, d, x, shift, 63)) } // sbfm
				}
			} else {
				op := match i.op {
					.shl { u32(0x9ac02000) }
					.shr { u32(0x9ac02400) }
					else { u32(0x9ac02800) }
				}
				ag.emit(a64_rrr(op, d, x, ag.src(i.b, c_x10)))
			}
			ag.st(d, i.dst)
		}
		.neg, .not {
			d := ag.dreg(i.dst)
			x := ag.src(i.a, c_x9)
			ag.emit(a64_rrr(if i.op == .neg { u32(0xcb0003e0) } else { u32(0xaa2003e0) }, d, 0, x)) // sub/orn d, xzr, x
			ag.st(d, i.dst)
		}
		.sext, .zext {
			d := ag.dreg(i.dst)
			x := ag.src(i.a, c_x9)
			if i.aux == 1 || i.aux == 2 || i.aux == 4 {
				ag.emit(a64_bfm(if i.op == .sext { u32(0x93400000) } else { u32(0xd3400000) }, d, x, 0, 8 * i.aux - 1))
			} else {
				ag.mov_reg(d, x)
			}
			ag.st(d, i.dst)
		}
		.setcc {
			ag.set_flag(ag.compare(i.a, i.b, ir.Cond(i.aux)), i.dst)
		}
		.fadd, .fsub, .fmul, .fdiv {
			op := match i.op {
				.fadd { u32(0x1e202800) }
				.fsub { u32(0x1e203800) }
				.fmul { u32(0x1e200800) }
				else { u32(0x1e201800) }
			}
			x := ag.fsrc(i.a, c_v16)
			y := ag.fsrc(i.b, c_v17)
			d := ag.fdst(i.dst)
			ag.emit(a64_rrr(op | a64_ftype(f.classes[i.a] == .f32), d, x, y))
			ag.fput(i.dst, d)
		}
		.fneg {
			x := ag.fsrc(i.a, c_v16)
			d := ag.fdst(i.dst)
			ag.emit(a64_rr(u32(0x1e214000) | a64_ftype(f.classes[i.a] == .f32), d, x))
			ag.fput(i.dst, d)
		}
		.fsetcc {
			x := ag.fsrc(i.a, c_v16)
			y := ag.fsrc(i.b, c_v17)
			ag.emit(a64_rrr(u32(0x1e202000) | a64_ftype(f.classes[i.a] == .f32), 0, x, y)) // fcmp x, y
			ag.set_flag(a64_float_cond(ir.Cond(i.aux)), i.dst)
		}
		.i2f, .u2f {
			x := ag.src(i.a, c_x9)
			d := ag.fdst(i.dst)
			op := if i.op == .u2f { u32(0x9e230000) } else { u32(0x9e220000) } // ucvtf/scvtf
			ag.emit(a64_rr(op | a64_ftype(f.classes[i.dst] == .f32), d, x))
			ag.fput(i.dst, d)
		}
		.f2i, .f2u {
			x := ag.fsrc(i.a, c_v16)
			d := ag.dreg(i.dst)
			op := if i.op == .f2u { u32(0x9e390000) } else { u32(0x9e380000) } // fcvtzu/fcvtzs
			ag.emit(a64_rr(op | a64_ftype(f.classes[i.a] == .f32), d, x))
			ag.st(d, i.dst)
		}
		.f2f {
			x := ag.fsrc(i.a, c_v16)
			d := ag.fdst(i.dst)
			if f.classes[i.a] == f.classes[i.dst] {
				ag.fmov_reg(d, x)
			} else if f.classes[i.a] == .f32 {
				ag.emit(a64_rr(0x1e22c000, d, x)) // fcvt d, s
			} else {
				ag.emit(a64_rr(0x1e624000, d, x)) // fcvt s, d
			}
			ag.fput(i.dst, d)
		}
		.bits2f {
			ag.ld(c_x9, i.a)
			ag.st(c_x9, i.dst)
		}
		.f2bits {
			ag.ld(c_x9, i.a)
			if f.classes[i.a] == .f32 {
				ag.emit(a64_bfm(0xd3400000, c_x9, c_x9, 0, 31)) // ubfm x9, x9, #0, #31
			}
			ag.st(c_x9, i.dst)
		}
		.load {
			base := ag.src(i.a, c_x10)
			if is_float_class(f.classes[i.dst]) {
				d := ag.fdst(i.dst)
				ag.fmem(true, f.classes[i.dst] == .f32, d, base, int(i.imm))
				ag.fput(i.dst, d)
			} else {
				d := ag.dreg(i.dst)
				ag.mem(true, i.aux, i.signed, d, base, int(i.imm))
				ag.st(d, i.dst)
			}
		}
		.store {
			base := ag.src(i.a, c_x10)
			if is_float_class(f.classes[i.b]) {
				ag.fmem(false, f.classes[i.b] == .f32, ag.fsrc(i.b, c_v16), base, int(i.imm))
			} else {
				v := if ag.remat[i.b] && ag.consts[i.b] == 0 { c_xsp } else { ag.src(i.b, c_x9) }
				ag.mem(false, i.aux, false, v, base, int(i.imm))
			}
		}
		.memcpy {
			ag.copy(ag.src(i.a, c_x9), ag.src(i.b, c_x10), int(i.imm))
		}
		.memzero {
			ag.zero(ag.src(i.a, c_x9), int(i.imm))
		}
		.label {
			ag.label_offs[i.aux] = ag.out.code.len
		}
		.jmp {
			ag.jump_to(i.aux, -1)
		}
		.jz, .jnz {
			r := ag.src(i.a, c_x9)
			ag.label_fixups << LabelFixup{
				at:    ag.out.code.len
				label: i.aux
			}
			ag.emit((if i.op == .jz { u32(0xb4000000) } else { u32(0xb5000000) }) | u32(r)) // cbz/cbnz
		}
		.call {
			ag.call(f, &f.calls[i.aux])
		}
		.ret {
			ag.ret(f, i.a)
		}
		.trap {
			ag.emit(c_a64_trap)
		}
	}
}

fn gen_arm64(g &ir.IRGen, data &u8, globals &u8) !&Arm64Gen {
	al := g.al
	ag := &Arm64Gen{
		out:          new_asm(al)
		fn_offsets:   []int{len: g.fns.len, init: -1, @allocator: al}
		fixups:       []Arm64Fixup{@allocator: al}
		data_base:    u64(data)
		globals_base: u64(globals)
		allocator:    al
	}
	for i, fe in g.fns {
		if fe.func != nil {
			ag.gen(fe.func, i)
		}
	}
	for fx in ag.fixups {
		to := ag.fn_offsets[fx.fn_index]
		if to < 0 {
			return error('jit: fn `${g.fns[fx.fn_index].key}` was not compiled'@error)
		}
		if fx.is_addr {
			// the code starts at a page boundary, so the page distance only depends on the code offsets
			pages := u32((to >> 12) - (fx.at >> 12))
			ag.out.set32(fx.at, ag.out.at32(fx.at) | ((pages & 3) << 29) | (((pages >> 2) & 0x7ffff) << 5))
			ag.out.set32(fx.at + 4, ag.out.at32(fx.at + 4) | (u32(to & 0xfff) << 10))
		} else {
			ag.patch_branch(fx.at, to)
		}
	}
	if ag.error_msg != '' {
		return error(ag.error_msg)
	}
	return ag
}
