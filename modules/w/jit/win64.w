// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import w.ir

// The W fns call each other with the System V convention of `codegen.w` on all hosts. On a Windows host, the
// calls of C fns and the fns C calls (the entry and the C callbacks) use the Windows x64 convention.

c_win64 :: $if @os.windows { true } $else { false } // `true` if C fns use the Windows x64 calling convention
c_win64_args :: [4]int{c_rcx, c_rdx, c_r8, c_r9} // Windows x64 integer argument registers
c_win64_shadow :: 32 // bytes of the shadow space a Windows x64 caller reserves for the 4 register arguments

// is_win64_reg_agg returns `true` if Windows x64 passes and returns an aggregate of `size` bytes in a register.
// Windows x64 passes a copy of another aggregate by its address and returns it to an address the caller passes.
fn is_win64_reg_agg(size int) bool {
	return size == 1 || size == 2 || size == 4 || size == 8
}

fn is_win64_sret(c &ir.Call) bool {
	return c.ret_kind == .mem && !is_win64_reg_agg(c.ret_agg.size)
}

// win64_stack_size returns the size of the outgoing area of the Windows x64 call `c`. The area has the shadow
// space, the stack arguments and the copies of the aggregate arguments.
fn (cg &CodeGen) win64_stack_size(c &ir.Call) int {
	n := c.args.len + if is_win64_sret(c) { 1 } else { 0 }
	size := c_win64_shadow + if n > 4 { 8 * (n - 4) } else { 0 }
	for arg in c.args {
		if arg.kind == .mem && !is_win64_reg_agg(arg.agg.size) {
			size = ir.align_up(size, 16) + ir.align_up(arg.agg.size, 16)
		}
	}
	return ir.align_up(size, 16)
}

fn (cg &CodeGen) call_win64(f &ir.Func, c &ir.Call) {
	a := &cg.out
	first := if is_win64_sret(c) { 1 } else { 0 }
	n := c.args.len + first
	copy_off := c_win64_shadow + if n > 4 { 8 * (n - 4) } else { 0 }
	// the copies of the aggregates change `rsi`, `rdi` and `rcx`, so they are first
	copies := []int{len: c.args.len, init: -1, @allocator: cg.allocator}
	for i, arg in c.args {
		if arg.kind == .mem && !is_win64_reg_agg(arg.agg.size) {
			copy_off = ir.align_up(copy_off, 16)
			copies[i] = copy_off
			cg.ld(c_rsi, arg.reg)
			a.lea(c_rdi, c_rsp, copy_off)
			a.mov_imm(c_rcx, arg.agg.size)
			a.byte(0xf3) // rep movsb
			a.byte(0xa4)
			copy_off += ir.align_up(arg.agg.size, 16)
		}
	}
	for i, arg in c.args {
		pos := first + i
		if pos >= 4 {
			cg.win64_arg(arg, copies[i], c_rax)
			a.store(c_rax, c_rsp, c_win64_shadow + 8 * (pos - 4), 8)
		}
	}
	if first == 1 {
		cg.ld(c_rcx, c.ret_reg)
	}
	for i, arg in c.args {
		pos := first + i
		if pos >= 4 {
			continue
		}
		if arg.kind == .f32 || arg.kind == .f64 {
			// a varargs fn reads a float argument from the integer register
			cg.fld(pos, f, arg.reg)
			cg.ld(c_win64_args[pos], arg.reg)
		} else {
			cg.win64_arg(arg, copies[i], c_win64_args[pos])
		}
	}
	if c.kind == .indirect {
		cg.ld(c_r10, c.target_reg)
	} else {
		a.mov_imm64(c_r10, c.addr)
	}
	a.call_reg(c_r10)
	match c.ret_kind {
		.gp {
			cg.st(c_rax, c.ret_reg)
		}
		.f32, .f64 {
			cg.fst(0, f, c.ret_reg)
		}
		.mem {
			if !is_win64_sret(c) {
				cg.ld(c_r10, c.ret_reg)
				cg.store_partial(c_rax, c_r10, 0, c.ret_agg.size)
			}
		}
		.none {}
	}
	copies.free()
}

// win64_arg loads the register value of the Windows x64 argument `arg` into `reg`. The value is the scalar, the
// bytes of an aggregate of 1, 2, 4 or 8 bytes, or the address of the copy at `copy_off` of another aggregate.
fn (cg &CodeGen) win64_arg(arg ir.CallArg, copy_off int, reg int) {
	if arg.kind != .mem {
		cg.ld(reg, arg.reg)
		return
	}
	if copy_off >= 0 {
		cg.out.lea(reg, c_rsp, copy_off)
		return
	}
	cg.ld(reg, arg.reg)
	cg.out.load(reg, reg, 0, arg.agg.size, false)
}

// prologue_win64 stores the incoming Windows x64 parameters of the fn `f` C calls to their slots.
fn (cg &CodeGen) prologue_win64(f &ir.Func) {
	a := &cg.out
	first := 0
	if f.ret_kind == .mem && !is_win64_reg_agg(f.ret_agg.size) {
		a.store(c_rcx, c_rbp, cg.sret_off, 8)
		first = 1
	}
	if f.env_reg >= 0 {
		cg.st(c_r11, f.env_reg)
	} else if f.env_slot >= 0 {
		a.store(c_r11, c_rbp, cg.slot_offs[f.env_slot], 8)
	}
	// the caller's stack arguments follow the return address and the shadow space
	for i, p in f.params {
		pos := first + i
		src := if pos < 4 { c_win64_args[pos] } else { c_rax }
		if pos >= 4 {
			a.load(c_rax, c_rbp, 16 + 8 * pos, 8, false)
		}
		dst := cg.slot_offs[p.slot]
		match p.kind {
			.gp {
				if p.reg >= 0 {
					cg.st(src, p.reg)
				} else {
					a.store(src, c_rbp, dst, 8)
				}
			}
			.f32, .f64 {
				if pos < 4 {
					if p.reg >= 0 {
						cg.fst(pos, f, p.reg)
					} else {
						a.fstore(pos, c_rbp, dst, p.kind == .f32)
					}
				} else if p.reg >= 0 {
					cg.st(c_rax, p.reg)
				} else {
					a.store(c_rax, c_rbp, dst, 8)
				}
			}
			.mem {
				if is_win64_reg_agg(p.agg.size) {
					a.mov_rr(c_r10, src)
					cg.store_partial(c_r10, c_rbp, dst, p.agg.size)
				} else {
					// the register has the address of the caller's copy
					a.mov_rr(c_r10, src)
					cg.copy_bytes(c_r10, dst, p.agg.size)
				}
			}
			.none {}
		}
	}
}

// copy_bytes copies `size` bytes at the address in `src` to `[rbp + dst]`. It changes `rax` and `r11`, not the
// argument registers.
fn (cg &CodeGen) copy_bytes(src int, dst int, size int) {
	done := 0
	for done < size {
		n := if size - done < 8 { size - done } else { 8 }
		cg.load_partial(c_rax, src, done, n)
		cg.store_partial(c_rax, c_rbp, dst + done, n)
		done += n
	}
}

// ret_win64 returns the value `r` from the fn `f` C calls, or no value if `r` < 0.
fn (cg &CodeGen) ret_win64(f &ir.Func, r int) {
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
				if is_win64_reg_agg(f.ret_agg.size) {
					cg.ld(c_rcx, r)
					cg.load_partial(c_rax, c_rcx, 0, f.ret_agg.size)
				} else {
					cg.ld(c_rsi, r)
					a.load(c_rdi, c_rbp, cg.sret_off, 8, false)
					a.mov_imm(c_rcx, f.ret_agg.size)
					a.byte(0xf3) // rep movsb
					a.byte(0xa4)
					a.load(c_rax, c_rbp, cg.sret_off, 8, false)
				}
			}
			.none {}
		}
	}
	cg.epilogue()
}

// save_win64_regs saves the registers Windows x64 preserves over a call and System V does not: `rsi`, `rdi` and
// `xmm6` to `xmm15`.
fn (cg &CodeGen) save_win64_regs() {
	a := &cg.out
	a.store(c_rsi, c_rbp, cg.win64_save_off, 8)
	a.store(c_rdi, c_rbp, cg.win64_save_off + 8, 8)
	for x in 6..16 {
		a.op_m(0xf3, false, 0x0f7f, x, c_rbp, cg.win64_save_off + 16 + 16 * (x - 6)) // movdqu [rbp + off], xmm
	}
}

fn (cg &CodeGen) restore_win64_regs() {
	a := &cg.out
	a.load(c_rsi, c_rbp, cg.win64_save_off, 8, false)
	a.load(c_rdi, c_rbp, cg.win64_save_off + 8, 8, false)
	for x in 6..16 {
		a.op_m(0xf3, false, 0x0f6f, x, c_rbp, cg.win64_save_off + 16 + 16 * (x - 6)) // movdqu xmm, [rbp + off]
	}
}

// sub_rsp emits `sub rsp, frame`. A Windows host gets a guard page below the stack, so the code touches each page
// of a frame of 4096 bytes or more.
fn (cg &CodeGen) sub_rsp(frame int) {
	a := &cg.out
	rest := frame
	if c_win64 {
		for rest >= 4096 {
			a.op_r(0, true, 0x81, 5, c_rsp) // sub rsp, 4096
			a.u32(4096)
			a.op_m(0, true, 0x83, 1, c_rsp, 0) // or qword [rsp], 0
			a.byte(0)
			rest -= 4096
		}
	}
	a.op_r(0, true, 0x81, 5, c_rsp) // sub rsp, rest
	a.u32(rest)
}
