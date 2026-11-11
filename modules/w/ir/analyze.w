// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub struct RegUsage {
	uses   []int
	consts []i64
	remat  []bool // `true` for a constant register
}

// analyze finds the constants and the number of uses of the registers of `f`.
pub fn analyze(f &Func, al mem.Allocator) RegUsage {
	n := f.classes.len
	an := RegUsage{
		uses:   []int{len: n, @allocator: al}
		consts: []i64{len: n, @allocator: al}
		remat:  []bool{len: n, @allocator: al}
	}
	defs := []int{len: n, @allocator: al}
	is_const := []bool{len: n, @allocator: al}
	for p in f.params {
		if p.reg >= 0 {
			defs[p.reg]++
		}
	}
	if f.env_reg >= 0 {
		defs[f.env_reg]++
	}
	for inst in f.insts {
		if inst.op == .call {
			c := f.calls[inst.aux]
			for arg in c.args {
				an.uses[arg.reg]++
			}
			if c.target_reg >= 0 {
				an.uses[c.target_reg]++
			}
			if c.ret_reg >= 0 {
				defs[c.ret_reg]++
			}
			continue
		}
		if inst.a >= 0 {
			an.uses[inst.a]++
		}
		if inst.b >= 0 {
			an.uses[inst.b]++
		}
		if inst.dst >= 0 {
			defs[inst.dst]++
			if inst.op == .iconst {
				is_const[inst.dst] = true
				an.consts[inst.dst] = inst.imm
			}
		}
	}
	for r in 0..n {
		an.remat[r] = is_const[r] && defs[r] == 1 && f.classes[r] == .gp
	}
	return an
}
