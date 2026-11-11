// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// amd64 general purpose registers.
c_rax :: 0
c_rcx :: 1
c_rdx :: 2
c_rbx :: 3
c_rsp :: 4
c_rbp :: 5
c_rsi :: 6
c_rdi :: 7
c_r8 :: 8
c_r9 :: 9
c_r10 :: 10
c_r11 :: 11

// amd64 condition codes of `jcc`/`setcc`.
c_cc_o :: 0x0
c_cc_b :: 0x2
c_cc_ae :: 0x3
c_cc_e :: 0x4
c_cc_ne :: 0x5
c_cc_be :: 0x6
c_cc_a :: 0x7
c_cc_s :: 0x8
c_cc_p :: 0xa
c_cc_np :: 0xb
c_cc_l :: 0xc
c_cc_ge :: 0xd
c_cc_le :: 0xe
c_cc_g :: 0xf

// Asm is amd64 machine code being assembled.
struct Asm {
	code []u8
}

fn new_asm(al mem.Allocator) Asm {
	return Asm{
		code: []u8{cap: 4096, @allocator: al}
	}
}

fn (a &Asm) byte(x int) {
	a.code << u8(x & 0xff)
}

fn (a &Asm) u32(x int) {
	u := u32(x)
	a.code << u8(u & 0xff)
	a.code << u8((u >> 8) & 0xff)
	a.code << u8((u >> 16) & 0xff)
	a.code << u8((u >> 24) & 0xff)
}

fn (a &Asm) u64(x u64) {
	for i := 0; i < 8; i++ {
		a.code << u8((x >> u64(8 * i)) & u64(0xff))
	}
}

// patch_rel32 points the rel32 at `at` to the code offset `to`.
fn (a &Asm) patch_rel32(at int, to int) {
	rel := u32(to - (at + 4))
	a.code[at] = u8(rel & 0xff)
	a.code[at + 1] = u8((rel >> 8) & 0xff)
	a.code[at + 2] = u8((rel >> 16) & 0xff)
	a.code[at + 3] = u8((rel >> 24) & 0xff)
}

// rex emits the REX prefix of an operation on `reg` and `rm`, if one is needed or `force` is `true`.
// `w` is `true` for a 64 bit operation, `force` for the byte registers `sil` and `dil`.
fn (a &Asm) rex(w bool, reg int, rm int, force bool) {
	r := 0x40
	if w {
		r |= 0x08
	}
	if reg >= 8 {
		r |= 0x04
	}
	if rm >= 8 {
		r |= 0x01
	}
	if r != 0x40 || force {
		a.byte(r)
	}
}

// opcode emits `op`. An opcode with a `0x0f` prefix is two bytes, like `0x0fb6`.
fn (a &Asm) opcode(op int) {
	if op > 0xff {
		a.byte(op >> 8)
	}
	a.byte(op)
}

// op_m emits `[prefix] op reg, [base + disp]`.
// NOTE: passing `0` as `prefix` results in no prefix emitted at all
fn (a &Asm) op_m(prefix int, w bool, op int, reg int, base int, disp int) {
	if prefix != 0 {
		a.byte(prefix)
	}
	a.rex(w, reg, base, false)
	a.opcode(op)
	a.byte(0x80 | ((reg & 7) << 3) | (base & 7))
	if (base & 7) == 4 {
		a.byte(0x24)
	}
	a.u32(disp)
}

fn (a &Asm) op_m8(op int, reg int, base int, disp int) {
	a.rex(false, reg, base, reg >= 4)
	a.opcode(op)
	a.byte(0x80 | ((reg & 7) << 3) | (base & 7))
	if (base & 7) == 4 {
		a.byte(0x24)
	}
	a.u32(disp)
}

// op_r emits `[prefix] op reg, rm` on two registers.
fn (a &Asm) op_r(prefix int, w bool, op int, reg int, rm int) {
	if prefix != 0 {
		a.byte(prefix)
	}
	a.rex(w, reg, rm, false)
	a.opcode(op)
	a.byte(0xc0 | ((reg & 7) << 3) | (rm & 7))
}

fn (a &Asm) mov_imm64(reg int, x u64) {
	a.rex(true, 0, reg, false)
	a.byte(0xb8 + (reg & 7))
	a.u64(x)
}

fn (a &Asm) mov_imm(reg int, x i64) {
	if x >= 0 && x <= i64(0xffffffff) {
		a.rex(false, 0, reg, false)
		a.byte(0xb8 + (reg & 7))
		a.u32(int(u32(u64(x))))
		return
	}
	if x >= i64(-2147483648) && x < 0 {
		a.rex(true, 0, reg, false)
		a.byte(0xc7)
		a.byte(0xc0 | (reg & 7))
		a.u32(int(x))
		return
	}
	a.mov_imm64(reg, u64(x))
}

fn (a &Asm) load(reg int, base int, disp int, size int, signed bool) {
	match size {
		1 { a.op_m(0, signed, if signed { 0x0fbe } else { 0x0fb6 }, reg, base, disp) }
		2 { a.op_m(0, signed, if signed { 0x0fbf } else { 0x0fb7 }, reg, base, disp) }
		4 {
			if signed {
				a.op_m(0, true, 0x63, reg, base, disp)
			} else {
				a.op_m(0, false, 0x8b, reg, base, disp)
			}
		}
		else { a.op_m(0, true, 0x8b, reg, base, disp) }
	}
}

fn (a &Asm) store(reg int, base int, disp int, size int) {
	match size {
		1 { a.op_m8(0x88, reg, base, disp) }
		2 { a.op_m(0x66, false, 0x89, reg, base, disp) }
		4 { a.op_m(0, false, 0x89, reg, base, disp) }
		else { a.op_m(0, true, 0x89, reg, base, disp) }
	}
}

fn (a &Asm) lea(reg int, base int, disp int) {
	a.op_m(0, true, 0x8d, reg, base, disp)
}

fn (a &Asm) mov_rr(dst int, src int) {
	a.op_r(0, true, 0x89, src, dst)
}

fn (a &Asm) fload(xmm int, base int, disp int, is_f32 bool) {
	a.op_m(if is_f32 { 0xf3 } else { 0xf2 }, false, 0x0f10, xmm, base, disp)
}

fn (a &Asm) fstore(xmm int, base int, disp int, is_f32 bool) {
	a.op_m(if is_f32 { 0xf3 } else { 0xf2 }, false, 0x0f11, xmm, base, disp)
}

// fop emits the scalar SSE operation `op` on `xmm` and `xmm2`, like `0x0f58` for an add.
fn (a &Asm) fop(op int, xmm int, xmm2 int, is_f32 bool) {
	a.op_r(if is_f32 { 0xf3 } else { 0xf2 }, false, op, xmm, xmm2)
}

fn (a &Asm) movq_to_xmm(xmm int, reg int) {
	a.op_r(0x66, true, 0x0f6e, xmm, reg)
}

fn (a &Asm) movq_from_xmm(reg int, xmm int) {
	a.op_r(0x66, true, 0x0f7e, xmm, reg)
}

fn (a &Asm) jmp_rel32() int {
	a.byte(0xe9)
	at := a.code.len
	a.u32(0)
	return at
}

fn (a &Asm) jcc_rel32(cc int) int {
	a.byte(0x0f)
	a.byte(0x80 | cc)
	at := a.code.len
	a.u32(0)
	return at
}

fn (a &Asm) call_rel32() int {
	a.byte(0xe8)
	at := a.code.len
	a.u32(0)
	return at
}

fn (a &Asm) call_reg(reg int) {
	a.rex(false, 0, reg, false)
	a.byte(0xff)
	a.byte(0xd0 | (reg & 7))
}

fn (a &Asm) setcc_movzx(cc int, reg int) {
	a.rex(false, 0, reg, reg >= 4)
	a.byte(0x0f)
	a.byte(0x90 | cc)
	a.byte(0xc0 | (reg & 7))
	a.rex(false, reg, reg, reg >= 4)
	a.byte(0x0f)
	a.byte(0xb6)
	a.byte(0xc0 | ((reg & 7) << 3) | (reg & 7))
}
