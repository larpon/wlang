// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.ir

c_gp_args :: [6]int{c_rdi, c_rsi, c_rdx, c_rcx, c_r8, c_r9} // System V integer argument registers

struct Fixup {
	at       int
	fn_index int
}

struct LabelFixup {
	at    int
	label int
}

struct CodeGen {
	out            Asm
	fn_offsets     []int // code offset of each fn, `-1` if not compiled
	fixups         []Fixup
	data_base      u64
	globals_base   u64
	allocator      mem.Allocator
	// state of the fn that `gen` compiles
	reg_offs       []int
	slot_offs      []int
	label_offs     []int
	label_fixups   []LabelFixup
	sret_off       int
	ret_label      int
	phys           []int // physical register of each IR register, `-1` if in frame slot
	classes        []ir.RegClass
	saved          []int // callee saved registers used by the function
	saved_offs     []int
	win64_saves    bool // `true` if the fn saves the registers of `save_win64_regs`
	win64_save_off int
	remat          []bool // `true` for a constant register
	consts         []i64
	uses           []int
}

struct CallPlace {
	in_regs   bool
	stack_off int
}

fn is_float_class(c ir.RegClass) bool {
	return c == .f32 || c == .f64
}

fn (cg &CodeGen) gen(f &ir.Func, fn_index int) {
	al := cg.allocator
	a := &cg.out
	cg.fn_offsets[fn_index] = a.code.len
	$if @d.jit_no_regalloc {
		cg.analyze(f)
		cg.phys = []int{len: f.classes.len, init: -1, @allocator: al}
	} $else {
		ir.promote_slots(f)
		cg.analyze(f)
		// the callee saved registers, and the vector registers for IR registers not live across a call
		cg.phys = allocate(f, cg.remat, RegPool{
			gp: [c_rbx, 12, 13, 14, 15]
			fp: [8, 9, 10, 11, 12, 13, 14, 15]
		}, []bool{}).phys
	}
	cg.classes = f.classes
	cg.saved = []int{@allocator: al}
	for r in cg.phys {
		if r >= 0 && f.classes.len > 0 && r !in cg.saved && is_gp_alloc_reg(r) {
			cg.saved << r
		}
	}
	// the frame has the slots, then one 8 byte slot per register, then the outgoing stack arguments
	off := 0
	cg.slot_offs = []int{len: f.slots.len, @allocator: al}
	for i, s in f.slots {
		off = ir.align_up(off + s.size, if s.align > 16 { 16 } else { s.align })
		cg.slot_offs[i] = -off
	}
	off = ir.align_up(off + 8, 8)
	cg.sret_off = -off
	cg.reg_offs = []int{len: f.classes.len, @allocator: al}
	for i in 0..f.classes.len {
		if cg.phys[i] < 0 && !cg.remat[i] {
			off += 8
			cg.reg_offs[i] = -off
		}
	}
	cg.saved_offs = []int{len: cg.saved.len, @allocator: al}
	for i in 0..cg.saved.len {
		off += 8
		cg.saved_offs[i] = -off
	}
	cg.win64_saves = c_win64 && f.is_c_entry
	if cg.win64_saves {
		off = ir.align_up(off + 16 + 16 * 10, 16)
		cg.win64_save_off = -off
	}
	out_args := 0
	for c in f.calls {
		n := cg.stack_args_size(&c)
		if n > out_args {
			out_args = n
		}
	}
	frame := ir.align_up(off + out_args, 16)
	cg.label_offs = []int{len: f.label_n + 2, init: -1, @allocator: al}
	cg.label_fixups = []LabelFixup{@allocator: al}
	a.byte(0x55) // push rbp
	a.mov_rr(c_rbp, c_rsp)
	cg.sub_rsp(frame)
	for i, r in cg.saved {
		a.store(r, c_rbp, cg.saved_offs[i], 8)
	}
	if cg.win64_saves {
		cg.save_win64_regs()
	}
	cg.prologue(f)
	for k := 0; k < f.insts.len; k++ {
		inst := f.insts[k]
		// compare used by the next branch becomes `cmp` and `jcc`
		if inst.op == .setcc && k + 1 < f.insts.len && cg.uses[inst.dst] == 1 {
			next := f.insts[k + 1]
			if (next.op == .jz || next.op == .jnz) && next.a == inst.dst {
				cc := cg.compare(inst.a, inst.b, ir.Cond(inst.aux))
				cg.jump_to(next.aux, if next.op == .jz { cc ^ 1 } else { cc })
				k++
				continue
			}
		}
		cg.inst(f, inst)
	}
	if !f.is_terminated() {
		cg.epilogue()
	}
	for lf in cg.label_fixups {
		a.patch_rel32(lf.at, cg.label_offs[lf.label])
	}
}

fn (cg &CodeGen) is_imm32(r int) bool {
	return cg.remat[r] && cg.consts[r] >= i64(-2147483648) && cg.consts[r] <= i64(2147483647)
}

// dreg returns the register that an operation computes the general purpose register `r` in.
fn (cg &CodeGen) dreg(r int) int {
	return if cg.phys[r] >= 0 { cg.phys[r] } else { c_rax }
}

// src returns the register that contains `r`. It loads `r` to `scratch` if `r` has no register.
fn (cg &CodeGen) src(r int, scratch int) int {
	if cg.phys[r] >= 0 && cg.classes[r] == .gp {
		return cg.phys[r]
	}
	cg.ld(scratch, r)
	return scratch
}

// alu emits the operation `ext`, `op_rr` or `op_rm` (an `add` or other) of `d` and the register `b`, as `d op= b`.
fn (cg &CodeGen) alu(ext int, op_rr int, op_rm int, d int, b int) {
	a := &cg.out
	if cg.is_imm32(b) {
		a.op_r(0, true, 0x81, ext, d)
		a.u32(int(cg.consts[b]))
	} else if cg.phys[b] >= 0 {
		a.op_r(0, true, op_rr, cg.phys[b], d)
	} else if cg.remat[b] {
		a.mov_imm(c_rcx, cg.consts[b])
		a.op_r(0, true, op_rr, c_rcx, d)
	} else {
		a.op_m(0, true, op_rm, d, c_rbp, cg.reg_offs[b])
	}
}

fn (cg &CodeGen) compare(x int, y int, c ir.Cond) int {
	left := cg.src(x, c_rax)
	cg.alu(7, 0x39, 0x3b, left, y)
	return cond_cc(c)
}

// prologue stores the incoming parameters of `f` to their slots.
fn (cg &CodeGen) prologue(f &ir.Func) {
	if c_win64 && f.is_c_entry {
		cg.prologue_win64(f)
		return
	}
	a := &cg.out
	gp := 0
	sse := 0
	stack := 16
	copies := []StackCopy{@allocator: cg.allocator}
	if f.ret_kind == .mem && f.ret_agg.in_memory {
		a.store(c_rdi, c_rbp, cg.sret_off, 8)
		gp = 1
	}
	if f.env_reg >= 0 {
		cg.st(c_r11, f.env_reg)
	} else if f.env_slot >= 0 {
		a.store(c_r11, c_rbp, cg.slot_offs[f.env_slot], 8)
	}
	for p in f.params {
		dst := cg.slot_offs[p.slot]
		match p.kind {
			.gp {
				src := if gp < 6 { c_gp_args[gp] } else { c_rax }
				if gp < 6 {
					gp++
				} else {
					a.load(c_rax, c_rbp, stack, 8, false)
					stack += 8
				}
				if p.reg >= 0 {
					cg.st(src, p.reg)
				} else {
					a.store(src, c_rbp, dst, 8)
				}
			}
			.f32, .f64 {
				if sse < 8 {
					if p.reg >= 0 {
						cg.fst(sse, f, p.reg)
					} else {
						a.fstore(sse, c_rbp, dst, false)
					}
					sse++
				} else {
					a.load(c_rax, c_rbp, stack, 8, false)
					if p.reg >= 0 {
						cg.st(c_rax, p.reg)
					} else {
						a.store(c_rax, c_rbp, dst, 8)
					}
					stack += 8
				}
			}
			.mem {
				need_gp := 0
				need_sse := 0
				for c in p.agg.classes {
					if c == .integer {
						need_gp++
					} else if c == .sse {
						need_sse++
					}
				}
				if !p.agg.in_memory && gp + need_gp <= 6 && sse + need_sse <= 8 {
					for i, c in p.agg.classes {
						if c == .none {
							continue
						}
						n := if p.agg.size - 8 * i < 8 { p.agg.size - 8 * i } else { 8 }
						if c == .integer {
							cg.store_partial(c_gp_args[gp], c_rbp, dst + 8 * i, n)
							gp++
						} else {
							a.movq_from_xmm(c_rax, sse)
							cg.store_partial(c_rax, c_rbp, dst + 8 * i, n)
							sse++
						}
					}
				} else {
					if p.agg.align > 8 {
						stack = ir.align_up(stack, 16)
					}
					copies << StackCopy{
						from: stack
						to:   dst
						size: p.agg.size
					}
					stack += ir.align_up(p.agg.size, 8)
				}
			}
			.none {}
		}
	}
	// the copies change `rsi`, `rdi` and `rcx`, so they come after the stores of all register parameters
	for c in copies {
		a.lea(c_rsi, c_rbp, c.from)
		a.lea(c_rdi, c_rbp, c.to)
		a.mov_imm(c_rcx, c.size)
		a.byte(0xf3) // rep movsb
		a.byte(0xa4)
	}
	copies.free()
}

struct StackCopy {
	from int
	to   int
	size int
}

fn (cg &CodeGen) epilogue() {
	if cg.win64_saves {
		cg.restore_win64_regs()
	}
	for i, r in cg.saved {
		cg.out.load(r, c_rbp, cg.saved_offs[i], 8, false)
	}
	cg.out.byte(0xc9) // leave
	cg.out.byte(0xc3) // ret
}

fn is_gp_alloc_reg(r int) bool {
	return r == c_rbx || (r >= 12 && r <= 15)
}

// store_partial stores the low `n` bytes of `reg`, 1 to 8, to `[base + disp]`. It changes `reg`.
fn (cg &CodeGen) store_partial(reg int, base int, disp int, n int) {
	a := &cg.out
	if n == 8 || n == 4 || n == 2 || n == 1 {
		a.store(reg, base, disp, n)
		return
	}
	done := 0
	for done < n {
		piece := if n - done >= 4 { 4 } else if n - done >= 2 { 2 } else { 1 }
		a.store(reg, base, disp + done, piece)
		a.op_r(0, true, 0xc1, 5, reg) // shr reg, piece * 8
		a.byte(piece * 8)
		done += piece
	}
}

// load_partial loads `n` bytes, 1 to 8, at `[base + disp]` into `reg`. It changes `r11` if `n` is not a power of 2.
fn (cg &CodeGen) load_partial(reg int, base int, disp int, n int) {
	a := &cg.out
	if n == 8 || n == 4 || n == 2 || n == 1 {
		a.load(reg, base, disp, n, false)
		return
	}
	a.op_r(0, false, 0x31, reg, reg) // xor reg, reg
	done := n
	for done > 0 {
		piece := if done >= 4 && done % 4 == 0 { 4 } else if done >= 2 && done % 2 == 0 { 2 } else { 1 }
		done -= piece
		a.op_r(0, true, 0xc1, 4, reg) // shl reg, piece * 8
		a.byte(piece * 8)
		a.load(c_r11, base, disp + done, piece, false)
		a.op_r(0, true, 0x09, c_r11, reg) // or reg, r11
	}
}

// ld loads the bits of the IR register `r` into the general purpose register `reg`.
fn (cg &CodeGen) ld(reg int, r int) {
	if cg.remat[r] {
		cg.out.mov_imm(reg, cg.consts[r])
		return
	}
	p := cg.phys[r]
	if p < 0 {
		cg.out.load(reg, c_rbp, cg.reg_offs[r], 8, false)
	} else if cg.classes[r] == .gp {
		if p != reg {
			cg.out.mov_rr(reg, p)
		}
	} else {
		cg.out.movq_from_xmm(reg, p)
	}
}

// st stores the general purpose register `reg` to the IR register `r`.
fn (cg &CodeGen) st(reg int, r int) {
	p := cg.phys[r]
	if p < 0 {
		cg.out.store(reg, c_rbp, cg.reg_offs[r], 8)
	} else if cg.classes[r] == .gp {
		if p != reg {
			cg.out.mov_rr(p, reg)
		}
	} else {
		cg.out.movq_to_xmm(p, reg)
	}
}

// fld loads the float IR register `r` into `xmm`.
fn (cg &CodeGen) fld(xmm int, f &ir.Func, r int) {
	p := cg.phys[r]
	if p < 0 {
		cg.out.fload(xmm, c_rbp, cg.reg_offs[r], f.classes[r] == .f32)
	} else if p != xmm {
		cg.out.op_r(0, false, 0x0f28, xmm, p) // movaps xmm, p
	}
}

// fst stores `xmm` to the float IR register `r`.
fn (cg &CodeGen) fst(xmm int, f &ir.Func, r int) {
	p := cg.phys[r]
	if p < 0 {
		cg.out.fstore(xmm, c_rbp, cg.reg_offs[r], f.classes[r] == .f32)
	} else if p != xmm {
		cg.out.op_r(0, false, 0x0f28, p, xmm) // movaps p, xmm
	}
}

fn (cg &CodeGen) jump_to(label int, cc int) {
	at := if cc < 0 { cg.out.jmp_rel32() } else { cg.out.jcc_rel32(cc) }
	cg.label_fixups << LabelFixup{
		at:    at
		label: label
	}
}

fn cond_cc(c ir.Cond) int {
	return match c {
		.eq { c_cc_e }
		.ne { c_cc_ne }
		.lt { c_cc_l }
		.le { c_cc_le }
		.gt { c_cc_g }
		.ge { c_cc_ge }
		.ult { c_cc_b }
		.ule { c_cc_be }
		.ugt { c_cc_a }
		.uge { c_cc_ae }
	}
}

fn (cg &CodeGen) inst(f &ir.Func, i ir.Inst) {
	a := &cg.out
	match i.op {
		.nop {}
		.iconst {
			if !cg.remat[i.dst] {
				d := cg.dreg(i.dst)
				a.mov_imm(d, i.imm)
				cg.st(d, i.dst)
			}
		}
		.fconst {
			a.mov_imm64(c_rax, u64(i.imm))
			cg.st(c_rax, i.dst)
		}
		.mov {
			if f.classes[i.dst] == .gp {
				d := cg.dreg(i.dst)
				cg.ld(d, i.a)
				cg.st(d, i.dst)
			} else {
				cg.fld(0, f, i.a)
				cg.fst(0, f, i.dst)
			}
		}
		.slot_addr {
			a.lea(c_rax, c_rbp, cg.slot_offs[i.aux] + int(i.imm))
			cg.st(c_rax, i.dst)
		}
		.data_addr {
			a.mov_imm64(c_rax, cg.data_base + u64(i.imm))
			cg.st(c_rax, i.dst)
		}
		.global_addr {
			a.mov_imm64(c_rax, cg.globals_base + u64(i.imm))
			cg.st(c_rax, i.dst)
		}
		.fn_addr {
			a.byte(0x48) // lea rax, [rip + rel32]
			a.byte(0x8d)
			a.byte(0x05)
			cg.fixups << Fixup{
				at:       a.code.len
				fn_index: i.aux
			}
			a.u32(0)
			cg.st(c_rax, i.dst)
		}
		.add, .sub, .and, .or, .xor {
			op := match i.op {
				.add { 0x01 }
				.sub { 0x29 }
				.and { 0x21 }
				.or { 0x09 }
				else { 0x31 }
			}
			ext := match i.op {
				.add { 0 }
				.sub { 5 }
				.and { 4 }
				.or { 1 }
				else { 6 }
			}
			d := cg.dreg(i.dst)
			if d != c_rax && cg.phys[i.b] == d {
				d = c_rax
			}
			cg.ld(d, i.a)
			cg.alu(ext, op, op + 2, d, i.b)
			cg.st(d, i.dst)
		}
		.mul {
			d := cg.dreg(i.dst)
			if d != c_rax && cg.phys[i.b] == d {
				d = c_rax
			}
			cg.ld(d, i.a)
			if cg.is_imm32(i.b) {
				a.op_r(0, true, 0x69, d, d) // imul d, d, imm32
				a.u32(int(cg.consts[i.b]))
			} else if cg.phys[i.b] >= 0 {
				a.op_r(0, true, 0x0faf, d, cg.phys[i.b])
			} else {
				cg.ld(c_rcx, i.b)
				a.op_r(0, true, 0x0faf, d, c_rcx)
			}
			cg.st(d, i.dst)
		}
		.sdiv, .srem, .udiv, .urem {
			cg.ld(c_rax, i.a)
			cg.ld(c_rcx, i.b)
			if i.op == .sdiv || i.op == .srem {
				a.byte(0x48) // cqo
				a.byte(0x99)
				a.op_r(0, true, 0xf7, 7, c_rcx) // idiv rcx
			} else {
				a.op_r(0, false, 0x31, c_rdx, c_rdx) // xor edx, edx
				a.op_r(0, true, 0xf7, 6, c_rcx) // div rcx
			}
			cg.st(if i.op == .sdiv || i.op == .udiv { c_rax } else { c_rdx }, i.dst)
		}
		.shl, .shr, .sar {
			ext := match i.op {
				.shl { 4 }
				.shr { 5 }
				else { 7 }
			}
			if cg.remat[i.b] {
				d := cg.dreg(i.dst)
				cg.ld(d, i.a)
				a.op_r(0, true, 0xc1, ext, d)
				a.byte(int(cg.consts[i.b] & 63))
				cg.st(d, i.dst)
			} else {
				cg.ld(c_rax, i.a)
				cg.ld(c_rcx, i.b)
				a.op_r(0, true, 0xd3, ext, c_rax)
				cg.st(c_rax, i.dst)
			}
		}
		.neg, .not {
			cg.ld(c_rax, i.a)
			a.op_r(0, true, 0xf7, if i.op == .neg { 3 } else { 2 }, c_rax)
			cg.st(c_rax, i.dst)
		}
		.sext, .zext {
			d := cg.dreg(i.dst)
			cg.ld(d, i.a)
			cg.extend(d, i.aux, i.op == .sext)
			cg.st(d, i.dst)
		}
		.setcc {
			cc := cg.compare(i.a, i.b, ir.Cond(i.aux))
			a.setcc_movzx(cc, c_rax)
			cg.st(c_rax, i.dst)
		}
		.fadd, .fsub, .fmul, .fdiv {
			is_f32 := f.classes[i.a] == .f32
			cg.fld(0, f, i.a)
			cg.fld(1, f, i.b)
			a.fop(match i.op {
				.fadd { 0x0f58 }
				.fsub { 0x0f5c }
				.fmul { 0x0f59 }
				else { 0x0f5e }
			}, 0, 1, is_f32)
			cg.fst(0, f, i.dst)
		}
		.fneg {
			is_f32 := f.classes[i.a] == .f32
			cg.fld(0, f, i.a)
			a.mov_imm64(c_rax, if is_f32 { u64(0x80000000) } else { u64(0x8000000000000000) })
			a.movq_to_xmm(1, c_rax)
			a.op_r(if is_f32 { 0 } else { 0x66 }, false, 0x0f57, 0, 1) // xorps/xorpd xmm0, xmm1
			cg.fst(0, f, i.dst)
		}
		.fsetcc {
			cg.fsetcc(f, i)
		}
		.i2f, .u2f {
			cg.ld(c_rax, i.a)
			cg.int_to_float(f.classes[i.dst] == .f32, i.op == .u2f)
			cg.fst(0, f, i.dst)
		}
		.f2i, .f2u {
			cg.fld(0, f, i.a)
			cg.float_to_int(f.classes[i.a] == .f32, i.op == .f2u)
			cg.st(c_rax, i.dst)
		}
		.f2f {
			cg.fld(0, f, i.a)
			if f.classes[i.a] != f.classes[i.dst] {
				if f.classes[i.a] == .f32 {
					a.fop(0x0f5a, 0, 0, true) // cvtss2sd xmm0, xmm0
				} else {
					a.fop(0x0f5a, 0, 0, false) // cvtsd2ss xmm0, xmm0
				}
			}
			cg.fst(0, f, i.dst)
		}
		.bits2f {
			cg.ld(c_rax, i.a)
			cg.st(c_rax, i.dst)
		}
		.f2bits {
			cg.ld(c_rax, i.a)
			if f.classes[i.a] == .f32 {
				cg.extend(c_rax, 4, false)
			}
			cg.st(c_rax, i.dst)
		}
		.load {
			base := cg.src(i.a, c_rcx)
			if is_float_class(f.classes[i.dst]) {
				a.fload(0, base, int(i.imm), f.classes[i.dst] == .f32)
				cg.fst(0, f, i.dst)
			} else {
				d := cg.dreg(i.dst)
				a.load(d, base, int(i.imm), i.aux, i.signed)
				cg.st(d, i.dst)
			}
		}
		.store {
			base := cg.src(i.a, c_rcx)
			if is_float_class(f.classes[i.b]) {
				cg.fld(0, f, i.b)
				a.fstore(0, base, int(i.imm), f.classes[i.b] == .f32)
			} else {
				v := cg.src(i.b, c_rax)
				a.store(v, base, int(i.imm), i.aux)
			}
		}
		.memcpy {
			if i.imm <= 64 {
				// the code copies a small block with unrolled moves
				dst := cg.src(i.a, c_rdi)
				src := cg.src(i.b, c_rsi)
				done := 0
				for done < int(i.imm) {
					n := int(i.imm) - done
					piece := if n >= 8 { 8 } else if n >= 4 { 4 } else if n >= 2 { 2 } else { 1 }
					a.load(c_rax, src, done, piece, false)
					a.store(c_rax, dst, done, piece)
					done += piece
				}
			} else {
				cg.ld(c_rdi, i.a)
				cg.ld(c_rsi, i.b)
				a.mov_imm(c_rcx, i.imm)
				a.byte(0xf3) // rep movsb
				a.byte(0xa4)
			}
		}
		.memzero {
			a.op_r(0, false, 0x31, c_rax, c_rax) // xor eax, eax
			if i.imm <= 64 {
				dst := cg.src(i.a, c_rdi)
				done := 0
				for done < int(i.imm) {
					n := int(i.imm) - done
					piece := if n >= 8 { 8 } else if n >= 4 { 4 } else if n >= 2 { 2 } else { 1 }
					a.store(c_rax, dst, done, piece)
					done += piece
				}
			} else {
				cg.ld(c_rdi, i.a)
				a.mov_imm(c_rcx, i.imm)
				a.byte(0xf3) // rep stosb
				a.byte(0xaa)
			}
		}
		.label {
			cg.label_offs[i.aux] = a.code.len
		}
		.jmp {
			cg.jump_to(i.aux, -1)
		}
		.jz, .jnz {
			r := cg.src(i.a, c_rax)
			a.op_r(0, true, 0x85, r, r) // test r, r
			cg.jump_to(i.aux, if i.op == .jz { c_cc_e } else { c_cc_ne })
		}
		.call {
			cg.call(f, &f.calls[i.aux])
		}
		.ret {
			cg.ret(f, i.a)
		}
		.trap {
			a.byte(0x0f) // ud2
			a.byte(0x0b)
		}
	}
}

fn (cg &CodeGen) extend(reg int, size int, signed bool) {
	a := &cg.out
	match size {
		1 { a.op_r(0, signed, if signed { 0x0fbe } else { 0x0fb6 }, reg, reg) }
		2 { a.op_r(0, signed, if signed { 0x0fbf } else { 0x0fb7 }, reg, reg) }
		4 {
			if signed {
				a.op_r(0, true, 0x63, reg, reg) // movsxd
			} else {
				a.op_r(0, false, 0x89, reg, reg) // mov r32, r32
			}
		}
		else {}
	}
}

fn (cg &CodeGen) fsetcc(f &ir.Func, i ir.Inst) {
	a := &cg.out
	is_f32 := f.classes[i.a] == .f32
	c := ir.Cond(i.aux)
	// `ucomis` sets the carry and the zero flag for an unordered operand, a NaN
	swap := c == .lt || c == .le || c == .ult || c == .ule
	cg.fld(0, f, if swap { i.b } else { i.a })
	cg.fld(1, f, if swap { i.a } else { i.b })
	a.op_r(if is_f32 { 0 } else { 0x66 }, false, 0x0f2e, 0, 1) // ucomis xmm0, xmm1
	match c {
		.eq {
			a.setcc_movzx(c_cc_e, c_rax)
			a.setcc_movzx(c_cc_np, c_rcx)
			a.op_r(0, false, 0x21, c_rcx, c_rax) // and eax, ecx
		}
		.ne {
			a.setcc_movzx(c_cc_ne, c_rax)
			a.setcc_movzx(c_cc_p, c_rcx)
			a.op_r(0, false, 0x09, c_rcx, c_rax) // or eax, ecx
		}
		.lt, .gt, .ult, .ugt {
			a.setcc_movzx(c_cc_a, c_rax)
		}
		else {
			a.setcc_movzx(c_cc_ae, c_rax)
		}
	}
	cg.st(c_rax, i.dst)
}

// int_to_float converts `rax` to a float in `xmm0`.
fn (cg &CodeGen) int_to_float(is_f32 bool, unsigned bool) {
	a := &cg.out
	prefix := if is_f32 { 0xf3 } else { 0xf2 }
	if !unsigned {
		a.op_r(prefix, true, 0x0f2a, 0, c_rax) // cvtsi2s xmm0, rax
		return
	}
	// value with top bit set is converted at half its value, lowest bit is kept for the rounding. Code then doubles the result
	a.op_r(0, true, 0x85, c_rax, c_rax) // test rax, rax
	big := a.jcc_rel32(c_cc_s)
	a.op_r(prefix, true, 0x0f2a, 0, c_rax)
	done := a.jmp_rel32()
	a.patch_rel32(big, a.code.len)
	a.mov_rr(c_rcx, c_rax)
	a.op_r(0, true, 0xd1, 5, c_rcx) // shr rcx, 1
	a.op_r(0, true, 0x83, 4, c_rax) // and rax, 1
	a.byte(1)
	a.op_r(0, true, 0x09, c_rax, c_rcx) // or rcx, rax
	a.op_r(prefix, true, 0x0f2a, 0, c_rcx)
	a.fop(0x0f58, 0, 0, is_f32) // add xmm0, xmm0
	a.patch_rel32(done, a.code.len)
}

// float_to_int converts float in `xmm0` to a truncated integer in `rax`.
fn (cg &CodeGen) float_to_int(is_f32 bool, unsigned bool) {
	a := &cg.out
	prefix := if is_f32 { 0xf3 } else { 0xf2 }
	if !unsigned {
		a.op_r(prefix, true, 0x0f2c, c_rax, 0) // cvtts2si rax, xmm0
		return
	}
	// code converts a value of 2^63 or more minus 2^63. Then sets the top bit.
	a.mov_imm64(c_rax, if is_f32 { u64(0x5f000000) } else { u64(0x43e0000000000000) })
	a.movq_to_xmm(1, c_rax)
	a.op_r(if is_f32 { 0 } else { 0x66 }, false, 0x0f2e, 0, 1) // ucomis xmm0, xmm1
	big := a.jcc_rel32(c_cc_ae)
	a.op_r(prefix, true, 0x0f2c, c_rax, 0)
	done := a.jmp_rel32()
	a.patch_rel32(big, a.code.len)
	a.fop(0x0f5c, 0, 1, is_f32) // sub xmm0, xmm1
	a.op_r(prefix, true, 0x0f2c, c_rax, 0)
	a.op_r(0, true, 0x0fba, 7, c_rax) // btc rax, 63
	a.byte(63)
	a.patch_rel32(done, a.code.len)
}

// arg_regs returns how many integer and vector registers the aggregate `agg` needs.
fn arg_regs(agg ir.AggAbi) [2]int {
	n := [2]int{}
	for c in agg.classes {
		if c == .integer {
			n[0]++
		} else if c == .sse {
			n[1]++
		}
	}
	return n
}

fn (cg &CodeGen) call_places(c &ir.Call) []CallPlace {
	places := []CallPlace{len: c.args.len, @allocator: cg.allocator}
	gp := if c.ret_kind == .mem && c.ret_agg.in_memory { 1 } else { 0 }
	sse := 0
	stack := 0
	for i, arg in c.args {
		match arg.kind {
			.gp {
				if gp < 6 {
					places[i].in_regs = true
					gp++
				} else {
					places[i].stack_off = stack
					stack += 8
				}
			}
			.f32, .f64 {
				if sse < 8 {
					places[i].in_regs = true
					sse++
				} else {
					places[i].stack_off = stack
					stack += 8
				}
			}
			.mem {
				n := arg_regs(arg.agg)
				if !arg.agg.in_memory && gp + n[0] <= 6 && sse + n[1] <= 8 {
					places[i].in_regs = true
					gp += n[0]
					sse += n[1]
				} else {
					if arg.agg.align > 8 {
						stack = ir.align_up(stack, 16)
					}
					places[i].stack_off = stack
					stack += ir.align_up(arg.agg.size, 8)
				}
			}
			.none {}
		}
	}
	return places
}

fn (cg &CodeGen) stack_args_size(c &ir.Call) int {
	if c_win64 && c.is_c {
		return cg.win64_stack_size(c)
	}
	places := cg.call_places(c)
	size := 0
	for i, p in places {
		if !p.in_regs {
			n := if c.args[i].kind == .mem { ir.align_up(c.args[i].agg.size, 8) } else { 8 }
			if p.stack_off + n > size {
				size = p.stack_off + n
			}
		}
	}
	places.free()
	return ir.align_up(size, 16)
}

fn (cg &CodeGen) call(f &ir.Func, c &ir.Call) {
	if c_win64 && c.is_c {
		cg.call_win64(f, c)
		return
	}
	a := &cg.out
	places := cg.call_places(c)
	// stack arguments go first, because their copies change `rsi`, `rdi` and `rcx`
	for i, arg in c.args {
		p := places[i]
		if p.in_regs {
			continue
		}
		if arg.kind == .mem {
			cg.ld(c_rsi, arg.reg)
			a.lea(c_rdi, c_rsp, p.stack_off)
			a.mov_imm(c_rcx, arg.agg.size)
			a.byte(0xf3) // rep movsb
			a.byte(0xa4)
		} else {
			cg.ld(c_rax, arg.reg)
			a.store(c_rax, c_rsp, p.stack_off, 8)
		}
	}
	gp := 0
	sse := 0
	if c.ret_kind == .mem && c.ret_agg.in_memory {
		cg.ld(c_rdi, c.ret_reg)
		gp = 1
	}
	for i, arg in c.args {
		if !places[i].in_regs {
			continue
		}
		match arg.kind {
			.gp {
				cg.ld(c_gp_args[gp], arg.reg)
				gp++
			}
			.f32, .f64 {
				cg.fld(sse, f, arg.reg)
				sse++
			}
			.mem {
				cg.ld(c_rax, arg.reg)
				for k, cls in arg.agg.classes {
					if cls == .none {
						continue
					}
					n := if arg.agg.size - 8 * k < 8 { arg.agg.size - 8 * k } else { 8 }
					if cls == .integer {
						cg.load_partial(c_gp_args[gp], c_rax, 8 * k, n)
						gp++
					} else {
						cg.load_partial(c_r10, c_rax, 8 * k, n)
						a.movq_to_xmm(sse, c_r10)
						sse++
					}
				}
			}
			.none {}
		}
	}
	match c.kind {
		.direct {
			at := a.call_rel32()
			cg.fixups << Fixup{
				at:       at
				fn_index: c.fn_index
			}
		}
		.indirect {
			cg.ld(c_r10, c.target_reg)
			if c.is_c {
				a.mov_imm(c_rax, sse)
			}
			a.call_reg(c_r10)
		}
		.extern {
			a.mov_imm64(c_r10, c.addr)
			a.mov_imm(c_rax, sse)
			a.call_reg(c_r10)
		}
	}
	match c.ret_kind {
		.gp {
			cg.st(c_rax, c.ret_reg)
		}
		.f32, .f64 {
			cg.fst(0, f, c.ret_reg)
		}
		.mem {
			if !c.ret_agg.in_memory {
				cg.ld(c_r10, c.ret_reg)
				int_regs := [2]int{c_rax, c_rdx}
				ni := 0
				ns := 0
				for k, cls in c.ret_agg.classes {
					if cls == .none {
						continue
					}
					n := if c.ret_agg.size - 8 * k < 8 { c.ret_agg.size - 8 * k } else { 8 }
					if cls == .integer {
						cg.store_partial(int_regs[ni], c_r10, 8 * k, n)
						ni++
					} else {
						a.movq_from_xmm(c_rcx, ns)
						cg.store_partial(c_rcx, c_r10, 8 * k, n)
						ns++
					}
				}
			}
		}
		.none {}
	}
	places.free()
}

// ret returns from `f` with the value `r`, or with no value if `r` < 0.
fn (cg &CodeGen) ret(f &ir.Func, r int) {
	if c_win64 && f.is_c_entry {
		cg.ret_win64(f, r)
		return
	}
	a := &cg.out
	if r >= 0 {
		match f.ret_kind {
			.gp {
				cg.ld(c_rax, r)
			}
			.f32, .f64 {
				cg.fld(0, f, r)
			}
			.mem {
				if f.ret_agg.in_memory {
					cg.ld(c_rsi, r)
					a.load(c_rdi, c_rbp, cg.sret_off, 8, false)
					a.mov_imm(c_rcx, f.ret_agg.size)
					a.byte(0xf3) // rep movsb
					a.byte(0xa4)
					a.load(c_rax, c_rbp, cg.sret_off, 8, false)
				} else {
					cg.ld(c_rcx, r)
					int_regs := [2]int{c_rax, c_rdx}
					ni := 0
					ns := 0
					for k, cls in f.ret_agg.classes {
						if cls == .none {
							continue
						}
						n := if f.ret_agg.size - 8 * k < 8 { f.ret_agg.size - 8 * k } else { 8 }
						if cls == .integer {
							cg.load_partial(int_regs[ni], c_rcx, 8 * k, n)
							ni++
						} else {
							cg.load_partial(c_rsi, c_rcx, 8 * k, n)
							a.movq_to_xmm(ns, c_rsi)
							ns++
						}
					}
				}
			}
			.none {}
		}
	}
	cg.epilogue()
}

fn (cg &CodeGen) analyze(f &ir.Func) {
	an := ir.analyze(f, cg.allocator)
	cg.uses = an.uses
	cg.consts = an.consts
	cg.remat = an.remat
}
