// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import dl
$import mem
$import w.ir

// The arm32 code generator makes A32 code for ARMv7 with VFP and the integer divide instructions, like the
// Raspberry Pi 2 and newer. Each IR register has an 8 byte frame slot. A general purpose value is a pair of 32-bit
// words, low word first. All calls use the AAPCS with VFP registers, a variadic C fn gets the base AAPCS. The
// closure environment is in `ip`.

c_arm_fp :: 11 // frame pointer register
c_arm_ip :: 12 // scratch register, has the closure environment on entry
c_arm_sp :: 13
c_arm_pc :: 15
c_arm_saved_size :: 40 // bytes of `r4` to `r12` and `lr` that the prologue pushes
c_arm_cacheflush :: 0xf0002 // the ARM private syscall `cacheflush`

// A32 condition codes
c_arm_eq :: 0
c_arm_ne :: 1
c_arm_hs :: 2
c_arm_lo :: 3
c_arm_mi :: 4
c_arm_hi :: 8
c_arm_ls :: 9
c_arm_ge :: 10
c_arm_lt :: 11
c_arm_gt :: 12
c_arm_le :: 13
c_arm_al :: 14

// A32 data processing operations
c_dp_and :: 0
c_dp_eor :: 1
c_dp_sub :: 2
c_dp_rsb :: 3
c_dp_add :: 4
c_dp_adc :: 5
c_dp_sbc :: 6
c_dp_rsc :: 7
c_dp_cmp :: 10
c_dp_cmn :: 11
c_dp_orr :: 12
c_dp_mov :: 13
c_dp_mvn :: 15

// A32 shift types
c_sh_lsl :: 0
c_sh_lsr :: 1
c_sh_asr :: 2

// Indexes of the `libgcc` helper fns in `ArmGen.helpers`
c_h_ldivmod :: 0
c_h_uldivmod :: 1
c_h_l2d :: 2
c_h_ul2d :: 3
c_h_l2f :: 4
c_h_ul2f :: 5
c_h_d2lz :: 6
c_h_d2ulz :: 7
c_h_f2lz :: 8
c_h_f2ulz :: 9

c_arm_helper_syms :: [10]string{
	'__aeabi_ldivmod', '__aeabi_uldivmod', '__aeabi_l2d', '__aeabi_ul2d', '__aeabi_l2f',
	'__aeabi_ul2f', '__aeabi_d2lz', '__aeabi_d2ulz', '__aeabi_f2lz', '__aeabi_f2ulz',
} // 64-bit helpers of the base AAPCS

fn (a &Asm) w32(x u32) {
	a.code << u8(x & 0xff)
	a.code << u8((x >> 8) & 0xff)
	a.code << u8((x >> 16) & 0xff)
	a.code << u8((x >> 24) & 0xff)
}

fn (a &Asm) at32(at int) u32 {
	return u32(a.code[at]) | (u32(a.code[at + 1]) << 8) | (u32(a.code[at + 2]) << 16) | (u32(a.code[at + 3]) << 24)
}

fn (a &Asm) set32(at int, x u32) {
	a.code[at] = u8(x & 0xff)
	a.code[at + 1] = u8((x >> 8) & 0xff)
	a.code[at + 2] = u8((x >> 16) & 0xff)
	a.code[at + 3] = u8((x >> 24) & 0xff)
}

// arm_cc returns the instruction `x` with the condition `cc`.
fn arm_cc(cc int, x u32) u32 {
	return (x & 0x0fffffff) | (u32(cc) << 28)
}

// arm_dp returns the data processing operation `op` of `rd`, `rn` and `rm`.
fn arm_dp(op int, s bool, rd int, rn int, rm int) u32 {
	sb := if s { 0x100000 } else { 0 }
	return u32(0xe0000000) | u32((op << 21) | sb | (rn << 16) | (rd << 12) | rm)
}

// arm_dpi returns the data processing operation `op` of `rd`, `rn` and the immediate `imm`, 0 to 255.
fn arm_dpi(op int, s bool, rd int, rn int, imm int) u32 {
	sb := if s { 0x100000 } else { 0 }
	return u32(0xe2000000) | u32((op << 21) | sb | (rn << 16) | (rd << 12) | imm)
}

// arm_dps returns the data processing operation `op` of `rd`, `rn` and `rm` shifted by `n`.
fn arm_dps(op int, s bool, rd int, rn int, rm int, sh int, n int) u32 {
	sb := if s { 0x100000 } else { 0 }
	return u32(0xe0000000) | u32((op << 21) | sb | (rn << 16) | (rd << 12) | ((n & 31) << 7) | (sh << 5) | rm)
}

// arm_dpr returns the data processing operation `op` of `rd`, `rn` and `rm` shifted by the register `rs`.
fn arm_dpr(op int, s bool, rd int, rn int, rm int, sh int, rs int) u32 {
	sb := if s { 0x100000 } else { 0 }
	return u32(0xe0000010) | u32((op << 21) | sb | (rn << 16) | (rd << 12) | (rs << 8) | (sh << 5) | rm)
}

fn arm_mov(rd int, rm int) u32 {
	return arm_dp(c_dp_mov, false, rd, 0, rm)
}

// arm_sret returns `true` if the AAPCS returns the aggregate `agg` to an address the caller passes in `r0`.
fn arm_sret(agg ir.AggAbi) bool {
	return agg.hfa == .none && agg.size > 4
}

struct ArmFixup {
	at       int
	fn_index int
	is_addr  bool // `true` for the `movw`, `movt`, `add pc` of a fn address, else a `bl`
}

// ArmItem is an argument or a parameter of a call.
struct ArmItem {
	kind     ir.ArgKind
	is_64bit bool
	agg      ir.AggAbi
}

enum ArmWhere {
	core // in `n` core registers from `reg`
	vfp // in `n` VFP registers from the single precision register `reg`
	stack // at `stack_off` in the stack arguments
	split // in the core registers from `reg` to `r3`, the rest at `stack_off`
}

struct ArmPlace {
	where     ArmWhere
	reg       int
	n         int
	stack_off int
}

// ArmAlloc is the assignment of the arguments of a call to registers and the stack.
struct ArmAlloc {
	places []ArmPlace
	ncrn   int // next core register
	nsaa   int // next stack argument offset
	sfree  u32 // free single precision VFP registers, bit `i` is `s<i>`
}

// vfp returns the first of `n` free consecutive VFP registers of `kind`, as a single precision register, or `-1`.
fn (al &ArmAlloc) vfp(kind ir.ArgKind, n int) int {
	step := if kind == .f64 { 2 } else { 1 }
	need := u32((1 << (n * step)) - 1)
	for s := 0; s + n * step <= 16; s += step {
		if ((al.sfree >> u32(s)) & need) == need {
			al.sfree &= ~(need << u32(s))
			return s
		}
	}
	al.sfree = 0
	return -1
}

fn (al &ArmAlloc) on_stack(words int, align8 bool) ArmPlace {
	al.ncrn = 4
	if align8 {
		al.nsaa = ir.align_up(al.nsaa, 8)
	}
	p := ArmPlace{
		where:     .stack
		stack_off: al.nsaa
	}
	al.nsaa += 4 * words
	return p
}

fn item_words(it ArmItem) int {
	if it.kind == .mem {
		return ir.align_up(it.agg.size, 4) / 4
	}
	if it.kind == .none {
		return 0
	}
	return if it.is_64bit || it.kind == .f64 { 2 } else { 1 }
}

// arm_place assigns the items of a call to registers and the stack, by the AAPCS. `sret` is `true` if `r0` has
// the address of the result, `variadic` for the base AAPCS of a variadic C fn.
fn arm_place(items []ArmItem, sret bool, variadic bool, a mem.Allocator) ArmAlloc {
	al := ArmAlloc{
		places: []ArmPlace{len: items.len, @allocator: a}
		ncrn:   if sret { 1 } else { 0 }
		sfree:  0xffff
	}
	for i, it in items {
		words := item_words(it)
		is_float := it.kind == .f32 || it.kind == .f64
		is_hfa := it.kind == .mem && it.agg.hfa != .none
		if !variadic && (is_float || is_hfa) {
			kind := if is_float { it.kind } else { it.agg.hfa }
			n := if is_float { 1 } else { it.agg.hfa_n }
			s := al.vfp(kind, n)
			if s >= 0 {
				al.places[i] = ArmPlace{
					where: .vfp
					reg:   s
					n:     n
				}
			} else {
				al.places[i] = al.on_stack(words, kind == .f64 || it.agg.align >= 8)
			}
			continue
		}
		align8 := (words == 2 && it.kind != .mem) || (it.kind == .mem && it.agg.align >= 8)
		if align8 && al.ncrn % 2 == 1 && al.ncrn < 4 {
			al.ncrn++
		}
		if al.ncrn + words <= 4 {
			al.places[i] = ArmPlace{
				where: .core
				reg:   al.ncrn
				n:     words
			}
			al.ncrn += words
		} else if it.kind == .mem && al.ncrn < 4 && al.nsaa == 0 {
			al.places[i] = ArmPlace{
				where: .split
				reg:   al.ncrn
				n:     4 - al.ncrn
			}
			al.nsaa = 4 * (words - (4 - al.ncrn))
			al.ncrn = 4
		} else {
			al.places[i] = al.on_stack(words, align8)
		}
	}
	return al
}

c_form_s :: u8(1) // high word of a value is the sign of its low word
c_form_z :: u8(2) // high word of a value is 0
c_arm_lr :: 14 // link register, a scratch register in the body of a fn

// arm_forms returns the `c_form_s` and `c_form_z` bits of each general purpose register of `f`.
fn arm_forms(f &ir.Func, al mem.Allocator) []u8 {
	n := f.classes.len
	forms := []u8{len: n, init: c_form_s | c_form_z, @allocator: al}
	for p in f.params {
		if p.reg >= 0 {
			forms[p.reg] = 0
		}
	}
	if f.env_reg >= 0 {
		forms[f.env_reg] = 0
	}
	for c in f.calls {
		if c.ret_kind == .gp {
			forms[c.ret_reg] = 0
		}
	}
	changed := true
	for changed {
		changed = false
		for inst in f.insts {
			if inst.dst < 0 || f.classes[inst.dst] != .gp {
				continue
			}
			v := forms[inst.dst] & inst_form(inst, f, forms)
			if v != forms[inst.dst] {
				forms[inst.dst] = v
				changed = true
			}
		}
	}
	return forms
}

fn inst_form(i ir.Inst, f &ir.Func, forms []u8) u8 {
	fa := if i.a >= 0 && f.classes[i.a] == .gp { forms[i.a] } else { u8(0) }
	fb := if i.b >= 0 && f.classes[i.b] == .gp { forms[i.b] } else { u8(0) }
	match i.op {
		.iconst {
			s := if i.imm >= i64(-2147483648) && i.imm <= i64(2147483647) { c_form_s } else { u8(0) }
			z := if i.imm >= 0 && i.imm <= i64(4294967295) { c_form_z } else { u8(0) }
			return s | z
		}
		.load {
			if i.aux >= 8 {
				return 0
			}
			if i.signed {
				return c_form_s
			}
			return if i.aux == 4 { c_form_z } else { c_form_s | c_form_z }
		}
		.sext {
			return if i.aux >= 8 { fa } else { c_form_s }
		}
		.zext {
			if i.aux >= 8 {
				return fa
			}
			return if i.aux == 4 { c_form_z } else { c_form_s | c_form_z }
		}
		.setcc, .fsetcc {
			return c_form_s | c_form_z
		}
		.slot_addr, .data_addr, .global_addr, .fn_addr {
			return c_form_z
		}
		.and {
			return ((fa | fb) & c_form_z) | (fa & fb & c_form_s)
		}
		.or, .xor {
			return fa & fb
		}
		.mov {
			return fa
		}
		.f2bits {
			return if f.classes[i.a] == .f32 { c_form_z } else { u8(0) }
		}
		.srem {
			return fa & fb & c_form_s
		}
		.udiv, .urem {
			return fa & fb & c_form_z
		}
		.shr {
			return fa & c_form_z
		}
		.sar {
			return fa & c_form_s
		}
		else {
			return 0
		}
	}
}

// arm_need marks that the code uses the high word of the register `r`. It returns `true` if that is new.
fn arm_need(f &ir.Func, forms []u8, needs &[]bool, r int) bool {
	if r < 0 || f.classes[r] != .gp || forms[r] != 0 || needs[r] {
		return false
	}
	needs[r] = true
	return true
}

// arm_div32 returns `true` if the division `i` uses the low words of its operands only.
fn arm_div32(i ir.Inst, forms []u8, dst_needs_high bool) bool {
	both := forms[i.a] & forms[i.b]
	return match i.op {
		.sdiv { (both & c_form_s) != 0 && !dst_needs_high }
		.srem { (both & c_form_s) != 0 }
		else { (both & c_form_z) != 0 }
	}
}

// arm_needs_high returns `true` for the general purpose registers of `f` with a used high word of no form.
fn arm_needs_high(f &ir.Func, forms []u8, remat []bool, al mem.Allocator) []bool {
	n := f.classes.len
	needs := []bool{len: n, @allocator: al}
	changed := true
	for changed {
		changed = false
		for inst in f.insts {
			d := inst.dst
			dst_needs_high := d >= 0 && f.classes[d] == .gp && forms[d] == 0 && needs[d]
			match inst.op {
				.add, .sub, .and, .or, .xor, .mul, .neg, .not, .shl {
					if dst_needs_high {
						changed = arm_need(f, forms, &needs, inst.a) || changed
						changed = arm_need(f, forms, &needs, inst.b) || changed
					}
				}
				.mov, .sext, .zext {
					if dst_needs_high && (inst.op == .mov || inst.aux >= 8) {
						changed = arm_need(f, forms, &needs, inst.a) || changed
					}
				}
				.shr, .sar, .jz, .jnz, .i2f, .u2f {
					changed = arm_need(f, forms, &needs, inst.a) || changed
				}
				.sdiv, .srem, .udiv, .urem {
					if !arm_div32(inst, forms, dst_needs_high) {
						changed = arm_need(f, forms, &needs, inst.a) || changed
						changed = arm_need(f, forms, &needs, inst.b) || changed
					}
				}
				.setcc {
					if (forms[inst.a] & forms[inst.b]) == 0 {
						changed = arm_need(f, forms, &needs, inst.a) || changed
						changed = arm_need(f, forms, &needs, inst.b) || changed
					}
				}
				.store {
					if inst.aux == 8 {
						changed = arm_need(f, forms, &needs, inst.b) || changed
					}
				}
				.bits2f {
					if f.classes[d] == .f64 {
						changed = arm_need(f, forms, &needs, inst.a) || changed
					}
				}
				.call {
					for arg in f.calls[inst.aux].args {
						if arg.is_64bit {
							changed = arm_need(f, forms, &needs, arg.reg) || changed
						}
					}
				}
				.ret {
					if f.ret_kind == .gp {
						changed = arm_need(f, forms, &needs, inst.a) || changed
					}
				}
				else {}
			}
		}
	}
	for r in 0..n {
		needs[r] = needs[r] && !remat[r]
	}
	return needs
}

// vfields returns the register fields of a VFP operation on `d`, `n` and `m`, single precision registers if `is_f32`, else double precision.
fn vfields(is_f32 bool, d int, n int, m int) u32 {
	if is_f32 {
		return u32(((d >> 1) << 12) | ((d & 1) << 22) | ((n >> 1) << 16) | ((n & 1) << 7) | (m >> 1) | ((m & 1) << 5))
	}
	return u32(((d & 15) << 12) | ((d >> 4) << 22) | ((n & 15) << 16) | ((n >> 4) << 7) | (m & 15) | ((m >> 4) << 5) | 0x100)
}

struct ArmGen {
	out          Asm
	fn_offsets   []int // code offset of each fn, `-1` if not compiled
	fixups       []ArmFixup
	data_base    u64
	globals_base u64
	helpers      [10]u64 // addresses of `c_arm_helper_syms`
	allocator    mem.Allocator
	// state of the fn that `gen` compiles
	reg_offs     []int
	slot_offs    []int
	label_offs   []int
	label_fixups []LabelFixup
	sret_off     int
	in_off       int // offset from `fp` of the stack arguments
	n_vsaved     int // number of VFP registers from `d8` that the fn saves
	classes      []ir.RegClass
	remat        []bool
	consts       []i64
	uses         []int
	phys         []int // core register of the low word, or VFP register `d<n>`, of each IR register, `-1` if none
	phys_hi      []int // core register of the high word of a register in `needs_high`
	forms        []u8
	needs_high   []bool // `true` for a register with its own high word, see `arm_needs_high`
}

fn (ag &ArmGen) emit(x u32) {
	ag.out.w32(x)
}

fn (ag &ArmGen) mov_imm(rd int, v u32) {
	if v <= 0xffff {
		ag.emit(u32(0xe3000000) | u32((int((v >> 12) & 0xf) << 16) | (rd << 12) | int(v & 0xfff)))
		return
	}
	if ~v <= 0xff {
		ag.emit(arm_dpi(c_dp_mvn, false, rd, 0, int(~v)))
		return
	}
	ag.emit(u32(0xe3000000) | u32((int((v >> 12) & 0xf) << 16) | (rd << 12) | int(v & 0xfff)))
	ag.emit(u32(0xe3400000) | u32((int((v >> 28) & 0xf) << 16) | (rd << 12) | int((v >> 16) & 0xfff)))
}

fn (ag &ArmGen) addr_ip(base int, off int) {
	ag.mov_imm(c_arm_ip, u32(off))
	ag.emit(arm_dp(c_dp_add, false, c_arm_ip, base, c_arm_ip))
}

// mem emits the load or store of `size` bytes, 1, 2 or 4, of `rt` at `[base + off]`. It changes `ip` for a far `off`.
fn (ag &ArmGen) mem(load bool, size int, signed bool, rt int, base int, off int) {
	lb := if load { 0x100000 } else { 0 }
	if size == 4 || (size == 1 && !(load && signed)) {
		b := base
		o := off
		if o < -4095 || o > 4095 {
			ag.addr_ip(base, off)
			b = c_arm_ip
			o = 0
		}
		ub := if o >= 0 { 0x800000 } else { 0 }
		bb := if size == 1 { 0x400000 } else { 0 }
		ag.emit(u32(0xe5000000) | u32(ub | bb | lb | (b << 16) | (rt << 12) | (if o >= 0 { o } else { -o })))
		return
	}
	b := base
	o := off
	if o < -255 || o > 255 {
		ag.addr_ip(base, off)
		b = c_arm_ip
		o = 0
	}
	ub := if o >= 0 { 0x800000 } else { 0 }
	m := if o >= 0 { o } else { -o }
	sh := 2 // `ldrsb`
	if size == 2 {
		sh = if load && signed { 3 } else { 1 }
	}
	ag.emit(u32(0xe1400090) | u32(ub | lb | (b << 16) | (rt << 12) | ((m >> 4) << 8) | (sh << 5) | (m & 0xf)))
}

// vmem emits the load or store of the VFP register `idx` at `[base + off]`. `idx` is a single precision
// register if `is_f32`, else a double precision one.
fn (ag &ArmGen) vmem(load bool, is_f32 bool, idx int, base int, off int) {
	b := base
	o := off
	if o < -1020 || o > 1020 || o % 4 != 0 {
		ag.addr_ip(base, off)
		b = c_arm_ip
		o = 0
	}
	ub := if o >= 0 { 0x800000 } else { 0 }
	lb := if load { 0x100000 } else { 0 }
	m := (if o >= 0 { o } else { -o }) / 4
	ag.emit(u32(0xed000a00) | u32(ub | lb | (b << 16) | m) | vfields(is_f32, idx, 0, 0))
}

// vop emits the VFP operation `base` on the registers `d`, `n` and `m` of the precision of `is_f32`.
fn (ag &ArmGen) vop(base u32, is_f32 bool, d int, n int, m int) {
	ag.emit(base | vfields(is_f32, d, n, m))
}

// vidx returns the VFP register of the scratch operand `k`, 0 or 1, of the precision of `is_f32`.
fn vidx(k int, is_f32 bool) int {
	return if is_f32 { 2 * k } else { k }
}

// lo returns the register with the low word of `r`. It loads the word into `scratch` if `r` has no register.
fn (ag &ArmGen) lo(r int, scratch int) int {
	if ag.phys[r] >= 0 {
		return ag.phys[r]
	}
	if ag.remat[r] {
		ag.mov_imm(scratch, u32(u64(ag.consts[r]) & 0xffffffff))
		return scratch
	}
	ag.mem(true, 4, false, scratch, c_arm_fp, ag.reg_offs[r])
	return scratch
}

// hi returns the register with the high word of `r`, `lo_reg` has its low word. It makes the word in
// `scratch` if `r` has no register for it.
fn (ag &ArmGen) hi(r int, lo_reg int, scratch int) int {
	if ag.remat[r] {
		ag.mov_imm(scratch, u32(u64(ag.consts[r]) >> 32))
		return scratch
	}
	if ag.needs_high[r] {
		if ag.phys_hi[r] >= 0 {
			return ag.phys_hi[r]
		}
		ag.mem(true, 4, false, scratch, c_arm_fp, ag.reg_offs[r] + 4)
		return scratch
	}
	if ag.forms[r] == c_form_s {
		ag.emit(arm_dps(c_dp_mov, false, scratch, 0, lo_reg, c_sh_asr, 31))
	} else {
		ag.emit(arm_dpi(c_dp_mov, false, scratch, 0, 0))
	}
	return scratch
}

// ld loads the words of `r` into `lo_reg` and, if `hi_reg` >= 0, `hi_reg`.
fn (ag &ArmGen) ld(lo_reg int, hi_reg int, r int) {
	l := ag.lo(r, lo_reg)
	if l != lo_reg {
		ag.emit(arm_mov(lo_reg, l))
	}
	if hi_reg >= 0 {
		h := ag.hi(r, lo_reg, hi_reg)
		if h != hi_reg {
			ag.emit(arm_mov(hi_reg, h))
		}
	}
}

fn (ag &ArmGen) dlo(r int, scratch int) int {
	return if ag.phys[r] >= 0 { ag.phys[r] } else { scratch }
}

fn (ag &ArmGen) dhi(r int, scratch int) int {
	return if ag.phys_hi[r] >= 0 { ag.phys_hi[r] } else { scratch }
}

// put stores the words in `lo_reg` and `hi_reg` to `r`. Only an `r` in `needs_high` gets the high word.
fn (ag &ArmGen) put(r int, lo_reg int, hi_reg int) {
	if ag.phys[r] >= 0 {
		if ag.phys[r] != lo_reg {
			ag.emit(arm_mov(ag.phys[r], lo_reg))
		}
	} else {
		ag.mem(false, 4, false, lo_reg, c_arm_fp, ag.reg_offs[r])
	}
	if !ag.needs_high[r] {
		return
	}
	if ag.phys_hi[r] >= 0 {
		if ag.phys_hi[r] != hi_reg {
			ag.emit(arm_mov(ag.phys_hi[r], hi_reg))
		}
	} else {
		ag.mem(false, 4, false, hi_reg, c_arm_fp, ag.reg_offs[r] + 4)
	}
}

// fphys returns the VFP register of the float `r` in its precision, or `-1`.
fn (ag &ArmGen) fphys(r int) int {
	p := ag.phys[r]
	if p < 0 {
		return -1
	}
	return if ag.classes[r] == .f32 { 2 * p } else { p }
}

// fsrc returns the VFP register with the float `r`. It loads `r` into the scratch operand `k` if it has none.
fn (ag &ArmGen) fsrc(r int, k int) int {
	p := ag.fphys(r)
	if p >= 0 {
		return p
	}
	is_f32 := ag.classes[r] == .f32
	ag.vmem(true, is_f32, vidx(k, is_f32), c_arm_fp, ag.reg_offs[r])
	return vidx(k, is_f32)
}

fn (ag &ArmGen) fdst(r int, k int) int {
	p := ag.fphys(r)
	return if p >= 0 { p } else { vidx(k, ag.classes[r] == .f32) }
}

// fput stores the VFP register `idx` to the float `r`.
fn (ag &ArmGen) fput(r int, idx int) {
	is_f32 := ag.classes[r] == .f32
	p := ag.fphys(r)
	if p < 0 {
		ag.vmem(false, is_f32, idx, c_arm_fp, ag.reg_offs[r])
	} else if p != idx {
		ag.vop(0xeeb00a40, is_f32, p, 0, idx) // vmov
	}
}

// float_words loads the bits of the float `r` into `r0` and, for a `.f64`, `r1`.
fn (ag &ArmGen) float_words(r int) {
	p := ag.fphys(r)
	if p < 0 {
		ag.mem(true, 4, false, 0, c_arm_fp, ag.reg_offs[r])
		if ag.classes[r] == .f64 {
			ag.mem(true, 4, false, 1, c_arm_fp, ag.reg_offs[r] + 4)
		}
	} else if ag.classes[r] == .f32 {
		ag.emit(u32(0xee100a10) | u32(((p >> 1) << 16) | ((p & 1) << 7))) // vmov r0, s
	} else {
		ag.emit(u32(0xec510b10) | u32(p)) // vmov r0, r1, d
	}
}

// put_float_words stores the bits in `r0` and, for a `.f64`, `r1` to the float `r`.
fn (ag &ArmGen) put_float_words(r int) {
	p := ag.fphys(r)
	if p < 0 {
		ag.mem(false, 4, false, 0, c_arm_fp, ag.reg_offs[r])
		if ag.classes[r] == .f64 {
			ag.mem(false, 4, false, 1, c_arm_fp, ag.reg_offs[r] + 4)
		}
	} else if ag.classes[r] == .f32 {
		ag.emit(u32(0xee000a10) | u32(((p >> 1) << 16) | ((p & 1) << 7))) // vmov s, r0
	} else {
		ag.emit(u32(0xec410b10) | u32(p)) // vmov d, r0, r1
	}
}

// branch emits a branch with the condition `cc` and returns its code offset.
fn (ag &ArmGen) branch(cc int) int {
	at := ag.out.code.len
	ag.emit(arm_cc(cc, u32(0x0a000000)))
	return at
}

// patch_branch points the branch or `bl` at `at` to the code offset `to`.
fn (ag &ArmGen) patch_branch(at int, to int) {
	rel := u32((to - (at + 8)) >> 2) & 0xffffff
	ag.out.set32(at, (ag.out.at32(at) & 0xff000000) | rel)
}

fn (ag &ArmGen) here(at int) {
	ag.patch_branch(at, ag.out.code.len)
}

fn (ag &ArmGen) jump_to(label int, cc int) {
	ag.label_fixups << LabelFixup{
		at:    ag.branch(cc)
		label: label
	}
}

fn (ag &ArmGen) call_helper(h int) {
	ag.mov_imm(c_arm_ip, u32(ag.helpers[h]))
	ag.emit(u32(0xe12fff30) | u32(c_arm_ip)) // blx ip
}

fn (ag &ArmGen) fp_addr(rd int, off int) {
	if off <= 0 && off >= -255 {
		ag.emit(arm_dpi(c_dp_sub, false, rd, c_arm_fp, -off))
	} else if off > 0 && off <= 255 {
		ag.emit(arm_dpi(c_dp_add, false, rd, c_arm_fp, off))
	} else {
		ag.mov_imm(rd, u32(off))
		ag.emit(arm_dp(c_dp_add, false, rd, c_arm_fp, rd))
	}
}

// copy copies `size` bytes from the address in `src` to the address in `dst` with `tmp`. A big copy changes
// `src`, `dst` and `lr`.
fn (ag &ArmGen) copy(dst int, src int, size int, tmp int) {
	done := 0
	if size > 64 {
		ag.mov_imm(c_arm_lr, u32(size / 4))
		top := ag.out.code.len
		ag.emit(u32(0xe4900004) | u32((src << 16) | (tmp << 12))) // ldr tmp, [src], #4
		ag.emit(u32(0xe4800004) | u32((dst << 16) | (tmp << 12))) // str tmp, [dst], #4
		ag.emit(arm_dpi(c_dp_sub, true, c_arm_lr, c_arm_lr, 1))
		ag.patch_branch(ag.branch(c_arm_ne), top)
		for k in 0..size % 4 {
			ag.mem(true, 1, false, tmp, src, k)
			ag.mem(false, 1, false, tmp, dst, k)
		}
		return
	}
	for done + 4 <= size {
		ag.mem(true, 4, false, tmp, src, done)
		ag.mem(false, 4, false, tmp, dst, done)
		done += 4
	}
	for done < size {
		ag.mem(true, 1, false, tmp, src, done)
		ag.mem(false, 1, false, tmp, dst, done)
		done++
	}
}

// zero stores `size` zero bytes at the address in `dst`, not `r0`. A big store changes `dst`, `r0` and `lr`.
fn (ag &ArmGen) zero(dst int, size int) {
	ag.emit(arm_dpi(c_dp_mov, false, 0, 0, 0))
	done := 0
	if size > 64 {
		ag.mov_imm(c_arm_lr, u32(size / 4))
		top := ag.out.code.len
		ag.emit(u32(0xe4800004) | u32(dst << 16)) // str r0, [dst], #4
		ag.emit(arm_dpi(c_dp_sub, true, c_arm_lr, c_arm_lr, 1))
		ag.patch_branch(ag.branch(c_arm_ne), top)
		for k in 0..size % 4 {
			ag.mem(false, 1, false, 0, dst, k)
		}
		return
	}
	for done + 4 <= size {
		ag.mem(false, 4, false, 0, dst, done)
		done += 4
	}
	for done < size {
		ag.mem(false, 1, false, 0, dst, done)
		done++
	}
}

fn (ag &ArmGen) gen(f &ir.Func, fn_index int) {
	al := ag.allocator
	a := &ag.out
	ag.fn_offsets[fn_index] = a.code.len
	$if !@d.jit_no_regalloc {
		ir.promote_slots(f)
	}
	n := f.classes.len
	an := ir.analyze(f, al)
	ag.remat = an.remat
	ag.consts = an.consts
	ag.uses = an.uses
	ag.classes = f.classes
	ag.forms = arm_forms(f, al)
	ag.needs_high = arm_needs_high(f, ag.forms, ag.remat, al)
	$if @d.jit_no_regalloc {
		ag.phys = []int{len: n, init: -1, @allocator: al}
		ag.phys_hi = []int{len: n, init: -1, @allocator: al}
	} $else {
		res := allocate(f, ag.remat, RegPool{
			gp:            [4, 5, 6, 7, 8, 9, 10]
			fp:            [8, 9, 10, 11, 12, 13, 14, 15]
			fp_cross_call: true
		}, ag.needs_high)
		ag.phys = res.phys
		ag.phys_hi = res.phys_hi
	}
	ag.n_vsaved = 0
	for r in 0..n {
		if ag.phys[r] >= 0 && f.classes[r] != .gp && ag.phys[r] - 7 > ag.n_vsaved {
			ag.n_vsaved = ag.phys[r] - 7
		}
	}
	ag.in_off = c_arm_saved_size + 8 * ag.n_vsaved
	// the frame has one 8 byte slot per register with no register near `fp`, then the result address and the slots
	off := 0
	ag.reg_offs = []int{len: n, @allocator: al}
	for r in 0..n {
		if !ag.remat[r] && ag.phys[r] < 0 {
			off += 8
			ag.reg_offs[r] = -off
		}
	}
	off += 8
	ag.sret_off = -off
	ag.slot_offs = []int{len: f.slots.len, @allocator: al}
	for i, s in f.slots {
		off = ir.align_up(off + ir.align_up(s.size, 4), if s.align > 8 { 8 } else { s.align })
		ag.slot_offs[i] = -off
	}
	out_args := 0
	for c in f.calls {
		pl := ag.place_call(&c)
		if pl.nsaa > out_args {
			out_args = pl.nsaa
		}
		pl.places.free()
	}
	frame := ir.align_up(off + out_args, 8)
	ag.label_offs = []int{len: f.label_n + 2, init: -1, @allocator: al}
	ag.label_fixups = []LabelFixup{@allocator: al}
	ag.emit(0xe92d5ff0) // push {r4-r12, lr}
	if ag.n_vsaved > 0 {
		ag.emit(u32(0xed2d8b00) | u32(2 * ag.n_vsaved)) // vpush {d8-...}
	}
	ag.emit(arm_mov(c_arm_fp, c_arm_sp))
	if frame <= 255 {
		ag.emit(arm_dpi(c_dp_sub, false, c_arm_sp, c_arm_sp, frame))
	} else {
		ag.mov_imm(c_arm_lr, u32(frame))
		ag.emit(arm_dp(c_dp_sub, false, c_arm_sp, c_arm_sp, c_arm_lr))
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

fn (ag &ArmGen) epilogue() {
	ag.emit(arm_mov(c_arm_sp, c_arm_fp))
	if ag.n_vsaved > 0 {
		ag.emit(u32(0xecbd8b00) | u32(2 * ag.n_vsaved)) // vpop {d8-...}
	}
	ag.emit(0xe8bd9ff0) // pop {r4-r12, pc}
}

fn (ag &ArmGen) place_call(c &ir.Call) ArmAlloc {
	items := []ArmItem{len: c.args.len, @allocator: ag.allocator}
	for i, arg in c.args {
		items[i] = ArmItem{
			kind:     arg.kind
			is_64bit: arg.is_64bit
			agg:      arg.agg
		}
	}
	pl := arm_place(items, c.ret_kind == .mem && arm_sret(c.ret_agg), c.is_variadic, ag.allocator)
	items.free()
	return pl
}

// prologue moves the incoming parameters of `f` to their registers and slots. The register parameters go
// first, so the stack parameters can use `r0` to `r3`.
fn (ag &ArmGen) prologue(f &ir.Func) {
	if f.env_reg >= 0 || f.env_slot >= 0 {
		ag.emit(arm_mov(c_arm_lr, c_arm_ip))
		if f.env_reg >= 0 {
			ag.put(f.env_reg, c_arm_lr, c_arm_lr)
		} else {
			ag.mem(false, 4, false, c_arm_lr, c_arm_fp, ag.slot_offs[f.env_slot])
		}
	}
	sret := f.ret_kind == .mem && arm_sret(f.ret_agg)
	if sret {
		ag.mem(false, 4, false, 0, c_arm_fp, ag.sret_off)
	}
	items := []ArmItem{len: f.params.len, @allocator: ag.allocator}
	for i, p in f.params {
		items[i] = ArmItem{
			kind:     p.kind
			is_64bit: p.is_64bit
			agg:      p.agg
		}
	}
	pl := arm_place(items, sret, false, ag.allocator)
	for i, p in f.params {
		pp := pl.places[i]
		if pp.where == .stack {
			continue
		}
		is_f32 := p.kind == .f32 || (p.kind == .mem && p.agg.hfa == .f32)
		if pp.where == .vfp {
			v := if is_f32 { pp.reg } else { pp.reg / 2 }
			if p.reg >= 0 {
				ag.fput(p.reg, v)
				continue
			}
			size := if is_f32 { 4 } else { 8 }
			for m in 0..pp.n {
				ag.vmem(false, is_f32, v + m, c_arm_fp, ag.slot_offs[p.slot] + size * m)
			}
			continue
		}
		if p.reg >= 0 {
			hi := pp.reg + 1
			if !p.is_64bit {
				hi = c_arm_lr
				if ag.needs_high[p.reg] {
					ag.emit(arm_dpi(c_dp_mov, false, c_arm_lr, 0, 0))
				}
			}
			ag.put(p.reg, pp.reg, hi)
			continue
		}
		for k in 0..pp.n {
			ag.mem(false, 4, false, pp.reg + k, c_arm_fp, ag.slot_offs[p.slot] + 4 * k)
		}
	}
	for i, p in f.params {
		pp := pl.places[i]
		if pp.where != .stack && pp.where != .split {
			continue
		}
		src := ag.in_off + pp.stack_off
		if p.reg >= 0 {
			if is_float_class(f.classes[p.reg]) {
				is_f32 := f.classes[p.reg] == .f32
				ag.vmem(true, is_f32, 0, c_arm_fp, src)
				ag.fput(p.reg, 0)
			} else {
				ag.mem(true, 4, false, 0, c_arm_fp, src)
				if p.is_64bit {
					ag.mem(true, 4, false, 1, c_arm_fp, src + 4)
				} else {
					ag.emit(arm_dpi(c_dp_mov, false, 1, 0, 0))
				}
				ag.put(p.reg, 0, 1)
			}
			continue
		}
		from := if pp.where == .split { pp.n } else { 0 }
		for k in from..item_words(items[i]) {
			ag.mem(true, 4, false, 0, c_arm_fp, src + 4 * (k - from))
			ag.mem(false, 4, false, 0, c_arm_fp, ag.slot_offs[p.slot] + 4 * k)
		}
	}
	pl.places.free()
	items.free()
}

// arg_word loads the 32-bit word `k` of the argument `arg` into `rt`. It changes `ip` and `lr`.
fn (ag &ArmGen) arg_word(arg ir.CallArg, k int, rt int) {
	if arg.kind == .mem {
		base := ag.lo(arg.reg, c_arm_ip)
		ag.mem(true, 4, false, rt, base, 4 * k)
		return
	}
	if is_float_class(ag.classes[arg.reg]) {
		p := ag.fphys(arg.reg)
		if p < 0 {
			ag.mem(true, 4, false, rt, c_arm_fp, ag.reg_offs[arg.reg] + 4 * k)
		} else if ag.classes[arg.reg] == .f32 {
			ag.emit(u32(0xee100a10) | u32(((p >> 1) << 16) | (rt << 12) | ((p & 1) << 7))) // vmov rt, s
		} else {
			lo_reg := if k == 0 { rt } else { c_arm_lr }
			hi_reg := if k == 0 { c_arm_lr } else { rt }
			ag.emit(u32(0xec500b10) | u32((hi_reg << 16) | (lo_reg << 12) | p)) // vmov lo, hi, d
		}
		return
	}
	l := ag.lo(arg.reg, rt)
	w := if k == 0 { l } else { ag.hi(arg.reg, l, rt) }
	if w != rt {
		ag.emit(arm_mov(rt, w))
	}
}

fn (ag &ArmGen) call(f &ir.Func, c &ir.Call) {
	pl := ag.place_call(c)
	// the stack arguments go first, the register arguments change `r0` to `r3`
	for i, arg in c.args {
		pp := pl.places[i]
		words := item_words(ArmItem{
			kind:     arg.kind
			is_64bit: arg.is_64bit
			agg:      arg.agg
		})
		if pp.where == .stack || pp.where == .split {
			from := if pp.where == .split { pp.n } else { 0 }
			for k in from..words {
				ag.arg_word(arg, k, 0)
				ag.mem(false, 4, false, 0, c_arm_sp, pp.stack_off + 4 * (k - from))
			}
		}
	}
	for i, arg in c.args {
		pp := pl.places[i]
		match pp.where {
			.core, .split {
				for k in 0..pp.n {
					ag.arg_word(arg, k, pp.reg + k)
				}
			}
			.vfp {
				if arg.kind == .mem {
					is_f32 := arg.agg.hfa == .f32
					base := ag.lo(arg.reg, c_arm_ip)
					for m in 0..pp.n {
						v := if is_f32 { pp.reg + m } else { pp.reg / 2 + m }
						ag.vmem(true, is_f32, v, base, m * if is_f32 { 4 } else { 8 })
					}
				} else {
					is_f32 := arg.kind == .f32
					v := if is_f32 { pp.reg } else { pp.reg / 2 }
					p := ag.fphys(arg.reg)
					if p >= 0 {
						ag.vop(0xeeb00a40, is_f32, v, 0, p) // vmov
					} else {
						ag.vmem(true, is_f32, v, c_arm_fp, ag.reg_offs[arg.reg])
					}
				}
			}
			.stack {}
		}
	}
	sret := c.ret_kind == .mem && arm_sret(c.ret_agg)
	if sret {
		ag.ld(0, -1, c.ret_reg)
	}
	match c.kind {
		.direct {
			ag.fixups << ArmFixup{
				at:       ag.out.code.len
				fn_index: c.fn_index
			}
			ag.emit(0xeb000000) // bl
		}
		.indirect {
			t := ag.lo(c.target_reg, c_arm_ip)
			ag.emit(u32(0xe12fff30) | u32(t)) // blx
		}
		.extern {
			ag.mov_imm(c_arm_ip, u32(c.addr))
			ag.emit(u32(0xe12fff30) | u32(c_arm_ip)) // blx ip
		}
	}
	match c.ret_kind {
		.gp {
			ag.put(c.ret_reg, 0, 1)
		}
		.f32, .f64 {
			if c.is_variadic {
				ag.put_float_words(c.ret_reg)
			} else {
				ag.fput(c.ret_reg, 0)
			}
		}
		.mem {
			if !sret {
				base := ag.lo(c.ret_reg, c_arm_ip)
				if c.ret_agg.hfa != .none {
					is_f32 := c.ret_agg.hfa == .f32
					for m in 0..c.ret_agg.hfa_n {
						ag.vmem(false, is_f32, m, base, m * if is_f32 { 4 } else { 8 })
					}
				} else {
					ag.store_partial(base, c.ret_agg.size)
				}
			}
		}
		.none {}
	}
	pl.places.free()
}

// store_partial stores the low `size` bytes of `r0`, 1 to 4, at the address in `base`. It changes `r0`.
fn (ag &ArmGen) store_partial(base int, size int) {
	match size {
		1 {
			ag.mem(false, 1, false, 0, base, 0)
		}
		2 {
			ag.mem(false, 2, false, 0, base, 0)
		}
		3 {
			ag.mem(false, 2, false, 0, base, 0)
			ag.emit(arm_dps(c_dp_mov, false, 0, 0, 0, c_sh_lsr, 16))
			ag.mem(false, 1, false, 0, base, 2)
		}
		else {
			ag.mem(false, 4, false, 0, base, 0)
		}
	}
}

// ret returns from `f` with the value `r`, or with no value if `r` < 0.
fn (ag &ArmGen) ret(f &ir.Func, r int) {
	if r >= 0 {
		match f.ret_kind {
			.gp {
				ag.ld(0, 1, r)
			}
			.f32, .f64 {
				ag.fput_to(r, 0)
			}
			.mem {
				if arm_sret(f.ret_agg) {
					ag.mem(true, 4, false, 1, c_arm_fp, ag.sret_off)
					ag.ld(2, -1, r)
					ag.copy(1, 2, f.ret_agg.size, 3)
				} else if f.ret_agg.hfa != .none {
					is_f32 := f.ret_agg.hfa == .f32
					base := ag.lo(r, c_arm_ip)
					for m in 0..f.ret_agg.hfa_n {
						ag.vmem(true, is_f32, m, base, m * if is_f32 { 4 } else { 8 })
					}
				} else {
					base := ag.lo(r, c_arm_ip)
					match f.ret_agg.size {
						1 {
							ag.mem(true, 1, false, 0, base, 0)
						}
						2 {
							ag.mem(true, 2, false, 0, base, 0)
						}
						3 {
							ag.mem(true, 2, false, 0, base, 0)
							ag.mem(true, 1, false, 1, base, 2)
							ag.emit(arm_dps(c_dp_orr, false, 0, 0, 1, c_sh_lsl, 16))
						}
						else {
							ag.mem(true, 4, false, 0, base, 0)
						}
					}
				}
			}
			.none {}
		}
	}
	ag.epilogue()
}

// fput_to moves the float `r` to the VFP register `idx` of its precision.
fn (ag &ArmGen) fput_to(r int, idx int) {
	is_f32 := ag.classes[r] == .f32
	p := ag.fphys(r)
	if p < 0 {
		ag.vmem(true, is_f32, idx, c_arm_fp, ag.reg_offs[r])
	} else if p != idx {
		ag.vop(0xeeb00a40, is_f32, idx, 0, p) // vmov
	}
}

// compare compares the registers `x` and `y` and returns the condition code of `c`. Values with a common form
// compare their low words.
fn (ag &ArmGen) compare(x int, y int, c ir.Cond) int {
	both := ag.forms[x] & ag.forms[y]
	lx := ag.lo(x, 0)
	if both != 0 {
		v := ag.consts[y]
		if ag.remat[y] && v >= 0 && v <= 255 {
			ag.emit(arm_dpi(c_dp_cmp, true, 0, lx, int(v)))
		} else if ag.remat[y] && v < 0 && v >= -255 {
			ag.emit(arm_dpi(c_dp_cmn, true, 0, lx, int(-v)))
		} else {
			ag.emit(arm_dp(c_dp_cmp, true, 0, lx, ag.lo(y, 2)))
		}
		// values with a high word of 0 compare unsigned
		if (both & c_form_s) == 0 {
			return arm_cond(match c {
				.lt { .ult }
				.le { .ule }
				.gt { .ugt }
				.ge { .uge }
				else { c }
			})
		}
		return arm_cond(c)
	}
	hx := ag.hi(x, lx, 1)
	ly := ag.lo(y, 2)
	hy := ag.hi(y, ly, 3)
	match c {
		.lt, .ge {
			ag.emit(arm_dp(c_dp_cmp, true, 0, lx, ly))
			ag.emit(arm_dp(c_dp_sbc, true, c_arm_ip, hx, hy))
			return if c == .lt { c_arm_lt } else { c_arm_ge }
		}
		.gt, .le {
			ag.emit(arm_dp(c_dp_cmp, true, 0, ly, lx))
			ag.emit(arm_dp(c_dp_sbc, true, c_arm_ip, hy, hx))
			return if c == .gt { c_arm_lt } else { c_arm_ge }
		}
		else {
			ag.emit(arm_dp(c_dp_cmp, true, 0, hx, hy))
			ag.emit(arm_cc(c_arm_eq, arm_dp(c_dp_cmp, true, 0, lx, ly)))
			return match c {
				.eq { c_arm_eq }
				.ne { c_arm_ne }
				.ult { c_arm_lo }
				.ule { c_arm_ls }
				.ugt { c_arm_hi }
				else { c_arm_hs }
			}
		}
	}
}

fn arm_cond(c ir.Cond) int {
	return match c {
		.eq { c_arm_eq }
		.ne { c_arm_ne }
		.lt { c_arm_lt }
		.le { c_arm_le }
		.gt { c_arm_gt }
		.ge { c_arm_ge }
		.ult { c_arm_lo }
		.ule { c_arm_ls }
		.ugt { c_arm_hi }
		.uge { c_arm_hs }
	}
}

fn (ag &ArmGen) set_flag(cc int, dst int) {
	dl := ag.dlo(dst, 0)
	ag.emit(arm_dpi(c_dp_mov, false, dl, 0, 0))
	ag.emit(arm_cc(cc, arm_dpi(c_dp_mov, false, dl, 0, 1)))
	ag.put(dst, dl, dl)
}

// small_imm returns the constant of `r` if it is from 0 to 255, else `-1`.
fn (ag &ArmGen) small_imm(r int) int {
	if ag.remat[r] && ag.consts[r] >= 0 && ag.consts[r] <= 255 {
		return int(ag.consts[r])
	}
	return -1
}

fn (ag &ArmGen) inst(f &ir.Func, i ir.Inst) {
	d := i.dst
	match i.op {
		.nop {}
		.iconst {
			if !ag.remat[d] {
				c := u64(i.imm)
				dl := ag.dlo(d, 0)
				dh := ag.dhi(d, 1)
				ag.mov_imm(dl, u32(c & 0xffffffff))
				if ag.needs_high[d] {
					ag.mov_imm(dh, u32(c >> 32))
				}
				ag.put(d, dl, dh)
			}
		}
		.fconst {
			c := u64(i.imm)
			ag.mov_imm(0, u32(c & 0xffffffff))
			ag.mov_imm(1, u32(c >> 32))
			ag.put_float_words(d)
		}
		.mov {
			if f.classes[d] == .gp {
				ag.copy_reg(d, i.a)
			} else {
				ag.fput(d, ag.fsrc(i.a, 0))
			}
		}
		.bits2f {
			ag.ld(0, if f.classes[d] == .f64 { 1 } else { -1 }, i.a)
			ag.put_float_words(d)
		}
		.f2bits {
			ag.float_words(i.a)
			if f.classes[i.a] == .f32 {
				ag.emit(arm_dpi(c_dp_mov, false, 1, 0, 0))
			}
			ag.put(d, 0, 1)
		}
		.slot_addr {
			dl := ag.dlo(d, 0)
			ag.fp_addr(dl, ag.slot_offs[i.aux] + int(i.imm))
			ag.put(d, dl, dl)
		}
		.data_addr, .global_addr {
			dl := ag.dlo(d, 0)
			ag.mov_imm(dl, u32((if i.op == .data_addr { ag.data_base } else { ag.globals_base }) + u64(i.imm)))
			ag.put(d, dl, dl)
		}
		.fn_addr {
			dl := ag.dlo(d, 0)
			ag.fixups << ArmFixup{
				at:       ag.out.code.len
				fn_index: i.aux
				is_addr:  true
			}
			ag.emit(u32(0xe3000000) | u32(c_arm_ip << 12)) // movw ip, #0
			ag.emit(u32(0xe3400000) | u32(c_arm_ip << 12)) // movt ip, #0
			ag.emit(arm_dp(c_dp_add, false, dl, c_arm_pc, c_arm_ip))
			ag.put(d, dl, dl)
		}
		.add, .sub, .and, .or, .xor {
			ag.alu(i)
		}
		.mul {
			ag.mul(i)
		}
		.sdiv, .srem, .udiv, .urem {
			ag.divide(i)
		}
		.shl, .shr, .sar {
			ag.shift(i)
		}
		.neg, .not {
			la := ag.lo(i.a, 0)
			dl := ag.dlo(d, 0)
			dh := ag.dhi(d, 1)
			if ag.needs_high[d] {
				ha := ag.hi(i.a, la, 1)
				if i.op == .neg {
					ag.emit(arm_dpi(c_dp_rsb, true, dl, la, 0))
					ag.emit(arm_dpi(c_dp_rsc, false, dh, ha, 0))
				} else {
					ag.emit(arm_dp(c_dp_mvn, false, dl, 0, la))
					ag.emit(arm_dp(c_dp_mvn, false, dh, 0, ha))
				}
			} else if i.op == .neg {
				ag.emit(arm_dpi(c_dp_rsb, false, dl, la, 0))
			} else {
				ag.emit(arm_dp(c_dp_mvn, false, dl, 0, la))
			}
			ag.put(d, dl, dh)
		}
		.sext, .zext {
			if i.aux >= 8 {
				ag.copy_reg(d, i.a)
				return
			}
			dl := ag.dlo(d, 0)
			la := ag.lo(i.a, dl)
			signed := i.op == .sext
			// `sxtb`/`uxtb` or `sxth`/`uxth`
			if i.aux == 1 {
				ag.emit(u32(if signed { 0xe6af0070 } else { 0xe6ef0070 }) | u32((dl << 12) | la))
			} else if i.aux == 2 {
				ag.emit(u32(if signed { 0xe6bf0070 } else { 0xe6ff0070 }) | u32((dl << 12) | la))
			} else if la != dl {
				ag.emit(arm_mov(dl, la))
			}
			ag.put(d, dl, dl)
		}
		.setcc {
			ag.set_flag(ag.compare(i.a, i.b, ir.Cond(i.aux)), d)
		}
		.fadd, .fsub, .fmul, .fdiv {
			is_f32 := f.classes[i.a] == .f32
			fa := ag.fsrc(i.a, 0)
			fb := ag.fsrc(i.b, 1)
			fd := ag.fdst(d, 0)
			ag.vop(match i.op {
				.fadd { u32(0xee300a00) }
				.fsub { u32(0xee300a40) }
				.fmul { u32(0xee200a00) }
				else { u32(0xee800a00) }
			}, is_f32, fd, fa, fb)
			ag.fput(d, fd)
		}
		.fneg {
			fa := ag.fsrc(i.a, 0)
			fd := ag.fdst(d, 0)
			ag.vop(0xeeb10a40, f.classes[i.a] == .f32, fd, 0, fa)
			ag.fput(d, fd)
		}
		.fsetcc {
			is_f32 := f.classes[i.a] == .f32
			fa := ag.fsrc(i.a, 0)
			fb := ag.fsrc(i.b, 1)
			ag.vop(0xeeb40a40, is_f32, fa, 0, fb) // vcmp
			ag.emit(0xeef1fa10) // vmrs APSR_nzcv, fpscr
			// the flags of an unordered compare, a NaN, make all conditions but `ne` false
			ag.set_flag(match ir.Cond(i.aux) {
				.eq { c_arm_eq }
				.ne { c_arm_ne }
				.lt, .ult { c_arm_mi }
				.le, .ule { c_arm_ls }
				.gt, .ugt { c_arm_gt }
				else { c_arm_ge }
			}, d)
		}
		.i2f, .u2f {
			ag.int_to_float(i, f.classes[d] == .f32)
		}
		.f2i, .f2u {
			ag.float_to_int(i, f.classes[i.a] == .f32)
		}
		.f2f {
			from_f32 := f.classes[i.a] == .f32
			ag.fput_to(i.a, 0)
			if from_f32 != (f.classes[d] == .f32) {
				ag.emit(if from_f32 { u32(0xeeb70ac0) } else { u32(0xeeb70bc0) }) // vcvt d0, s0 or s0, d0
			}
			ag.fput(d, 0)
		}
		.load {
			base := ag.lo(i.a, 2)
			off := int(i.imm)
			if is_float_class(f.classes[d]) {
				ag.mem(true, 4, false, 0, base, off)
				if f.classes[d] == .f64 {
					ag.mem(true, 4, false, 1, base, off + 4)
				}
				ag.put_float_words(d)
				return
			}
			dl := ag.dlo(d, 0)
			dh := ag.dhi(d, 1)
			if i.aux == 8 {
				ag.mem(true, 4, false, dl, base, off)
				if ag.needs_high[d] {
					ag.mem(true, 4, false, dh, base, off + 4)
				}
			} else {
				ag.mem(true, i.aux, i.signed, dl, base, off)
			}
			ag.put(d, dl, dh)
		}
		.store {
			base := ag.lo(i.a, 2)
			off := int(i.imm)
			if is_float_class(f.classes[i.b]) {
				ag.float_words(i.b)
				ag.mem(false, 4, false, 0, base, off)
				if f.classes[i.b] == .f64 {
					ag.mem(false, 4, false, 1, base, off + 4)
				}
				return
			}
			lv := ag.lo(i.b, 0)
			if i.aux == 8 {
				hv := ag.hi(i.b, lv, 1)
				ag.mem(false, 4, false, lv, base, off)
				ag.mem(false, 4, false, hv, base, off + 4)
			} else {
				ag.mem(false, i.aux, false, lv, base, off)
			}
		}
		.memcpy {
			ag.ld(0, -1, i.a)
			ag.ld(1, -1, i.b)
			ag.copy(0, 1, int(i.imm), 3)
		}
		.memzero {
			ag.ld(1, -1, i.a)
			ag.zero(1, int(i.imm))
		}
		.label {
			ag.label_offs[i.aux] = ag.out.code.len
		}
		.jmp {
			ag.jump_to(i.aux, c_arm_al)
		}
		.jz, .jnz {
			la := ag.lo(i.a, 0)
			if ag.forms[i.a] != 0 {
				ag.emit(arm_dpi(c_dp_cmp, true, 0, la, 0))
			} else {
				ag.emit(arm_dp(c_dp_orr, true, c_arm_ip, la, ag.hi(i.a, la, 1)))
			}
			ag.jump_to(i.aux, if i.op == .jz { c_arm_eq } else { c_arm_ne })
		}
		.call {
			ag.call(f, &f.calls[i.aux])
		}
		.ret {
			ag.ret(f, i.a)
		}
		.trap {
			ag.emit(0xe7f000f0) // udf
		}
	}
}

fn (ag &ArmGen) copy_reg(d int, a int) {
	dl := ag.dlo(d, 0)
	dh := ag.dhi(d, 1)
	la := ag.lo(a, dl)
	ha := if ag.needs_high[d] { ag.hi(a, la, dh) } else { dh }
	ag.put(d, la, ha)
}

// alu emits an `add`, `sub`, `and`, `or` or `xor`. A register with no high word only gets the low word.
fn (ag &ArmGen) alu(i ir.Inst) {
	d := i.dst
	op := match i.op {
		.add { c_dp_add }
		.sub { c_dp_sub }
		.and { c_dp_and }
		.or { c_dp_orr }
		else { c_dp_eor }
	}
	la := ag.lo(i.a, 0)
	dl := ag.dlo(d, 0)
	dh := ag.dhi(d, 1)
	if !ag.needs_high[d] {
		imm := ag.small_imm(i.b)
		if imm >= 0 {
			ag.emit(arm_dpi(op, false, dl, la, imm))
		} else if (i.op == .add || i.op == .sub) && ag.remat[i.b] && ag.consts[i.b] < 0 && ag.consts[i.b] >= -255 {
			ag.emit(arm_dpi(if i.op == .add { c_dp_sub } else { c_dp_add }, false, dl, la, int(-ag.consts[i.b])))
		} else {
			ag.emit(arm_dp(op, false, dl, la, ag.lo(i.b, 2)))
		}
		ag.put(d, dl, dh)
		return
	}
	lb := ag.lo(i.b, 2)
	ha := ag.hi(i.a, la, 1)
	hb := ag.hi(i.b, lb, 3)
	match i.op {
		.add {
			ag.emit(arm_dp(c_dp_add, true, dl, la, lb))
			ag.emit(arm_dp(c_dp_adc, false, dh, ha, hb))
		}
		.sub {
			ag.emit(arm_dp(c_dp_sub, true, dl, la, lb))
			ag.emit(arm_dp(c_dp_sbc, false, dh, ha, hb))
		}
		else {
			ag.emit(arm_dp(op, false, dl, la, lb))
			ag.emit(arm_dp(op, false, dh, ha, hb))
		}
	}
	ag.put(d, dl, dh)
}

fn (ag &ArmGen) mul(i ir.Inst) {
	d := i.dst
	la := ag.lo(i.a, 0)
	lb := ag.lo(i.b, 2)
	dl := ag.dlo(d, 0)
	if !ag.needs_high[d] {
		ag.emit(u32(0xe0000090) | u32((dl << 16) | (lb << 8) | la)) // mul dl, la, lb
		ag.put(d, dl, dl)
		return
	}
	ha := ag.hi(i.a, la, 1)
	hb := ag.hi(i.b, lb, 3)
	ag.emit(u32(0xe0000090) | u32((c_arm_lr << 16) | (hb << 8) | la)) // mul lr, la, hb
	ag.emit(u32(0xe0200090) | u32((c_arm_lr << 16) | (c_arm_lr << 12) | (lb << 8) | ha)) // mla lr, ha, lb, lr
	ag.emit(u32(0xe0800090) | u32((3 << 16) | (1 << 12) | (lb << 8) | la)) // umull r1, r3, la, lb
	ag.emit(arm_dp(c_dp_add, false, 3, 3, c_arm_lr))
	ag.put(d, 1, 3)
}

// divide emits a division or remainder. Values of a form use `sdiv`/`udiv`, others check their values at run
// time: values of 32 bits use `sdiv`/`udiv`, others a `libgcc` helper.
fn (ag &ArmGen) divide(i ir.Inst) {
	d := i.dst
	signed := i.op == .sdiv || i.op == .srem
	is_rem := i.op == .srem || i.op == .urem
	div := if signed { u32(0xe710f010) } else { u32(0xe730f010) }
	if arm_div32(i, ag.forms, ag.needs_high[d]) {
		la := ag.lo(i.a, 0)
		lb := ag.lo(i.b, 2)
		dl := ag.dlo(d, 0)
		ag.emit(div | u32((c_arm_lr << 16) | (lb << 8) | la)) // sdiv/udiv lr, la, lb
		if is_rem {
			ag.emit(u32(0xe0600090) | u32((dl << 16) | (la << 12) | (lb << 8) | c_arm_lr)) // mls dl, lr, lb, la
		} else {
			ag.emit(arm_mov(dl, c_arm_lr))
		}
		ag.put(d, dl, dl)
		return
	}
	ag.ld(0, 1, i.a)
	ag.ld(2, 3, i.b)
	slow := [2]int{-1, -1}
	if signed {
		ag.emit(arm_dps(c_dp_cmp, true, 0, 1, 0, c_sh_asr, 31))
		ag.emit(arm_cc(c_arm_eq, arm_dps(c_dp_cmp, true, 0, 3, 2, c_sh_asr, 31)))
		slow[0] = ag.branch(c_arm_ne)
		// `-2^31 / -1` does not fit 32 bits
		ag.emit(arm_dpi(c_dp_cmn, true, 0, 2, 1))
		slow[1] = ag.branch(c_arm_eq)
	} else {
		ag.emit(arm_dp(c_dp_orr, true, c_arm_ip, 1, 3))
		slow[0] = ag.branch(c_arm_ne)
	}
	ag.emit(div | u32((c_arm_lr << 16) | (2 << 8) | 0)) // sdiv/udiv lr, r0, r2
	if is_rem {
		ag.emit(u32(0xe0600090) | u32((0 << 16) | (0 << 12) | (2 << 8) | c_arm_lr)) // mls r0, lr, r2, r0
	} else {
		ag.emit(arm_mov(0, c_arm_lr))
	}
	if signed {
		ag.emit(arm_dps(c_dp_mov, false, 1, 0, 0, c_sh_asr, 31))
	} else {
		ag.emit(arm_dpi(c_dp_mov, false, 1, 0, 0))
	}
	done := ag.branch(c_arm_al)
	for at in slow {
		if at >= 0 {
			ag.here(at)
		}
	}
	ag.call_helper(if signed { c_h_ldivmod } else { c_h_uldivmod })
	if is_rem {
		ag.emit(arm_mov(0, 2))
		ag.emit(arm_mov(1, 3))
	}
	ag.here(done)
	ag.put(d, 0, 1)
}

// shift emits a shift. A register with no high word only gets the low word.
fn (ag &ArmGen) shift(i ir.Inst) {
	d := i.dst
	if !ag.remat[i.b] {
		// a register shift by 32 or more gives 0, so the parts of the other word drop out
		ag.ld(0, 1, i.a)
		ag.ld(2, -1, i.b)
		ag.emit(arm_dpi(c_dp_and, false, 2, 2, 63))
		ag.emit(arm_dpi(c_dp_sub, false, 3, 2, 32))
		ag.emit(arm_dpi(c_dp_rsb, false, c_arm_ip, 2, 32))
		match i.op {
			.shl {
				ag.emit(arm_dpr(c_dp_mov, false, 1, 0, 1, c_sh_lsl, 2))
				ag.emit(arm_dpr(c_dp_orr, false, 1, 1, 0, c_sh_lsl, 3))
				ag.emit(arm_dpr(c_dp_orr, false, 1, 1, 0, c_sh_lsr, c_arm_ip))
				ag.emit(arm_dpr(c_dp_mov, false, 0, 0, 0, c_sh_lsl, 2))
			}
			.shr {
				ag.emit(arm_dpr(c_dp_mov, false, 0, 0, 0, c_sh_lsr, 2))
				ag.emit(arm_dpr(c_dp_orr, false, 0, 0, 1, c_sh_lsr, 3))
				ag.emit(arm_dpr(c_dp_orr, false, 0, 0, 1, c_sh_lsl, c_arm_ip))
				ag.emit(arm_dpr(c_dp_mov, false, 1, 0, 1, c_sh_lsr, 2))
			}
			else {
				// an arithmetic shift by 32 or more fills with the sign, so the high word part needs a condition
				ag.emit(arm_dpr(c_dp_mov, false, 0, 0, 0, c_sh_lsr, 2))
				ag.emit(arm_dpr(c_dp_orr, false, 0, 0, 1, c_sh_lsl, c_arm_ip))
				ag.emit(arm_dpi(c_dp_sub, true, 3, 2, 32))
				ag.emit(arm_cc(c_arm_ge, arm_dpr(c_dp_orr, false, 0, 0, 1, c_sh_asr, 3)))
				ag.emit(arm_dpr(c_dp_mov, false, 1, 0, 1, c_sh_asr, 2))
			}
		}
		ag.put(d, 0, 1)
		return
	}
	n := int(ag.consts[i.b] & 63)
	if n == 0 {
		ag.copy_reg(d, i.a)
		return
	}
	la := ag.lo(i.a, 0)
	dl := ag.dlo(d, 0)
	dh := ag.dhi(d, 1)
	dst_needs_high := ag.needs_high[d]
	if i.op == .shl {
		if dst_needs_high {
			ha := ag.hi(i.a, la, 1)
			if n < 32 {
				ag.emit(arm_dps(c_dp_mov, false, dh, 0, ha, c_sh_lsl, n))
				ag.emit(arm_dps(c_dp_orr, false, dh, dh, la, c_sh_lsr, 32 - n))
			} else {
				ag.emit(arm_dps(c_dp_mov, false, dh, 0, la, c_sh_lsl, n - 32))
			}
		}
		if n < 32 {
			ag.emit(arm_dps(c_dp_mov, false, dl, 0, la, c_sh_lsl, n))
		} else {
			ag.emit(arm_dpi(c_dp_mov, false, dl, 0, 0))
		}
		ag.put(d, dl, dh)
		return
	}
	sh := if i.op == .shr { c_sh_lsr } else { c_sh_asr }
	ha := ag.hi(i.a, la, 1)
	if n < 32 {
		ag.emit(arm_dps(c_dp_mov, false, dl, 0, la, c_sh_lsr, n))
		ag.emit(arm_dps(c_dp_orr, false, dl, dl, ha, c_sh_lsl, 32 - n))
		if dst_needs_high {
			ag.emit(arm_dps(c_dp_mov, false, dh, 0, ha, sh, n))
		}
	} else {
		if n == 32 {
			ag.emit(arm_mov(dl, ha))
		} else {
			ag.emit(arm_dps(c_dp_mov, false, dl, 0, ha, sh, n - 32))
		}
		if dst_needs_high {
			if i.op == .shr {
				ag.emit(arm_dpi(c_dp_mov, false, dh, 0, 0))
			} else {
				ag.emit(arm_dps(c_dp_mov, false, dh, 0, ha, c_sh_asr, 31))
			}
		}
	}
	ag.put(d, dl, dh)
}

// int_to_float converts an integer to a float. A value of a form, or of 32 bits at run time, uses `vcvt`,
// others a `libgcc` helper.
fn (ag &ArmGen) int_to_float(i ir.Inst, is_f32 bool) {
	unsigned := i.op == .u2f
	form := ag.forms[i.a]
	// a value with a high word of 0 converts as an unsigned 32-bit value
	from_s32 := !unsigned && (form & c_form_s) != 0
	from_u32 := (form & c_form_z) != 0
	if from_s32 || from_u32 {
		la := ag.lo(i.a, 0)
		ag.emit(u32(0xee000a10) | u32(la << 12)) // vmov s0, la
		ag.vop(if from_s32 { u32(0xeeb80ac0) } else { u32(0xeeb80a40) }, is_f32, 0, 0, 0) // vcvt from s0
		ag.fput(i.dst, 0)
		return
	}
	ag.ld(0, 1, i.a)
	if unsigned {
		ag.emit(arm_dpi(c_dp_cmp, true, 0, 1, 0))
	} else {
		ag.emit(arm_dps(c_dp_cmp, true, 0, 1, 0, c_sh_asr, 31))
	}
	slow := ag.branch(c_arm_ne)
	ag.emit(0xee000a10) // vmov s0, r0
	ag.vop(if unsigned { u32(0xeeb80a40) } else { u32(0xeeb80ac0) }, is_f32, 0, 0, 0) // vcvt from s0
	done := ag.branch(c_arm_al)
	ag.here(slow)
	if is_f32 {
		ag.call_helper(if unsigned { c_h_ul2f } else { c_h_l2f })
		ag.emit(0xee000a10) // vmov s0, r0
	} else {
		ag.call_helper(if unsigned { c_h_ul2d } else { c_h_l2d })
		ag.emit(0xec410b10) // vmov d0, r0, r1
	}
	ag.here(done)
	ag.fput(i.dst, 0)
}

// float_to_int truncates a float to a 64-bit integer. Values of 32 bits use `vcvt`, others a `libgcc` helper.
fn (ag &ArmGen) float_to_int(i ir.Inst, is_f32 bool) {
	unsigned := i.op == .f2u
	ag.fput_to(i.a, 0)
	ag.emit((if unsigned { u32(0xeebc1ac0) } else { u32(0xeebd1ac0) }) | (if is_f32 { u32(0) } else { u32(0x100) })) // vcvt s2 from s0/d0
	ag.emit(0xee110a10) // vmov r0, s2
	// `vcvt` saturates, so a limit value can be a bigger value
	slow := [2]int{-1, -1}
	if unsigned {
		ag.emit(arm_dpi(c_dp_cmn, true, 0, 0, 1))
		slow[0] = ag.branch(c_arm_eq)
		ag.emit(arm_dpi(c_dp_mov, false, 1, 0, 0))
	} else {
		ag.mov_imm(2, 0x7fffffff)
		ag.emit(arm_dp(c_dp_cmp, true, 0, 0, 2))
		slow[0] = ag.branch(c_arm_eq)
		ag.emit(arm_dpi(c_dp_add, false, 2, 2, 1))
		ag.emit(arm_dp(c_dp_cmp, true, 0, 0, 2))
		slow[1] = ag.branch(c_arm_eq)
		ag.emit(arm_dps(c_dp_mov, false, 1, 0, 0, c_sh_asr, 31))
	}
	done := ag.branch(c_arm_al)
	for at in slow {
		if at >= 0 {
			ag.here(at)
		}
	}
	if is_f32 {
		ag.emit(0xee100a10) // vmov r0, s0
		ag.call_helper(if unsigned { c_h_f2ulz } else { c_h_f2lz })
	} else {
		ag.emit(0xec510b10) // vmov r0, r1, d0
		ag.call_helper(if unsigned { c_h_d2ulz } else { c_h_d2lz })
	}
	ag.here(done)
	ag.put(i.dst, 0, 1)
}

fn gen_arm32(g &ir.IRGen, data &u8, globals &u8) !&ArmGen {
	al := g.al
	ag := &ArmGen{
		out:          new_asm(al)
		fn_offsets:   []int{len: g.fns.len, init: -1, @allocator: al}
		fixups:       []ArmFixup{@allocator: al}
		data_base:    u64(data)
		globals_base: u64(globals)
		allocator:    al
	}
	$if @arch.arm32 {
		lib := dl.open('libgcc_s.so.1', dl.c_rtld_now)
		if lib == nil {
			return error('jit: the arm32 helpers need `libgcc_s.so.1`'@error)
		}
		for h, sym in c_arm_helper_syms {
			p := dl.sym(lib, sym)
			if p == nil {
				return error('jit: `libgcc_s.so.1` has no `${sym}`'@error)
			}
			ag.helpers[h] = u64(p)
		}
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
			// `add rd, pc, ip` reads `pc` as its own address plus 8
			rel := u32(to - (fx.at + 16))
			ag.out.set32(fx.at, ag.out.at32(fx.at) | ((rel & 0xf000) << 4) | (rel & 0xfff))
			ag.out.set32(fx.at + 4, ag.out.at32(fx.at + 4) | ((rel & 0xf0000000) >> 12) | ((rel >> 16) & 0xfff))
		} else {
			ag.patch_branch(fx.at, to)
		}
	}
	return ag
}
