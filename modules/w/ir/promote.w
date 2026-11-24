// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// SlotUse is how the IR uses a frame slot, see `promote_slots`.
struct SlotUse {
	ok    bool = true
	size  int
	class RegClass
	seen  bool
}

// promote_slots replaces the slots of `f` by registers if the IR only loads and stores them whole, as one scalar.
pub fn promote_slots(f &Func) {
	al := f.allocator
	uses := []SlotUse{len: f.slots.len, @allocator: al}
	addr_slot := []int{len: f.classes.len, init: -1, @allocator: al}
	for p in f.params {
		match p.kind {
			.mem, .none { uses[p.slot].ok = false }
			// parameter is placed in a fitting register...
			.gp { mark_slot_use(&uses[p.slot], true, 8, .gp) }
			.f32 { mark_slot_use(&uses[p.slot], true, 4, .f32) }
			.f64 { mark_slot_use(&uses[p.slot], true, 8, .f64) }
		}
	}
	for inst in f.insts {
		if inst.op == .slot_addr {
			if inst.imm == 0 {
				addr_slot[inst.dst] = inst.aux
			} else {
				uses[inst.aux].ok = false
			}
		}
	}
	for inst in f.insts {
		match inst.op {
			.slot_addr {}
			.load {
				if s := slot_of(addr_slot, inst.a) {
					mark_slot_use(&uses[s], inst.imm == 0, inst.aux, f.classes[inst.dst])
				}
			}
			.store {
				if s := slot_of(addr_slot, inst.a) {
					mark_slot_use(&uses[s], inst.imm == 0 && inst.b != inst.a, inst.aux, f.classes[inst.b])
				}
				if s := slot_of(addr_slot, inst.b) {
					uses[s].ok = false
				}
			}
			.memzero {
				if s := slot_of(addr_slot, inst.a) {
					if inst.imm > 8 || inst.imm != f.slots[s].size {
						uses[s].ok = false
					}
				}
			}
			.call {
				c := f.calls[inst.aux]
				for arg in c.args {
					disqualify(addr_slot, &uses, arg.reg)
				}
				disqualify(addr_slot, &uses, c.target_reg)
				disqualify(addr_slot, &uses, c.ret_reg)
			}
			else {
				disqualify(addr_slot, &uses, inst.a)
				disqualify(addr_slot, &uses, inst.b)
			}
		}
	}
	regs := []int{len: f.slots.len, init: -1, @allocator: al}
	for i, u in uses {
		if u.ok && f.slots[i].size <= 8 {
			class := if u.seen { u.class } else { .gp }
			regs[i] = f.new_reg(class)
		}
	}
	out := []Inst{cap: f.insts.len, @allocator: al}
	for inst in f.insts {
		match inst.op {
			.slot_addr {
				if inst.imm == 0 && regs[inst.aux] >= 0 {
					continue
				}
			}
			.load {
				if s := slot_of(addr_slot, inst.a) {
					if regs[s] >= 0 {
						v := regs[s]
						if f.classes[v] == .gp && inst.aux < 8 {
							out << Inst{
								op:  if inst.signed { .sext } else { .zext }
								dst: inst.dst
								a:   v
								aux: inst.aux
							}
						} else {
							out << Inst{
								op:  .mov
								dst: inst.dst
								a:   v
							}
						}
						continue
					}
				}
			}
			.store {
				if s := slot_of(addr_slot, inst.a) {
					if regs[s] >= 0 {
						out << Inst{
							op:  .mov
							dst: regs[s]
							a:   inst.b
						}
						continue
					}
				}
			}
			.memzero {
				if s := slot_of(addr_slot, inst.a) {
					if regs[s] >= 0 {
						out << Inst{
							op:  if f.classes[regs[s]] == .gp { .iconst } else { .fconst }
							dst: regs[s]
						}
						continue
					}
				}
			}
			else {}
		}
		out << inst
	}
	f.insts = out
	for i, p in f.params {
		if regs[p.slot] >= 0 {
			f.params[i].reg = regs[p.slot]
		}
	}
	if f.env_slot >= 0 && regs[f.env_slot] >= 0 {
		f.env_reg = regs[f.env_slot]
	}
}

fn slot_of(addr_slot []int, r int) ?int {
	if r < 0 || addr_slot[r] < 0 {
		return none
	}
	return addr_slot[r]
}

fn disqualify(addr_slot []int, uses &[]SlotUse, r int) {
	if s := slot_of(addr_slot, r) {
		uses[s].ok = false
	}
}

// mark_slot_use marks usage / access of `size` bytes of class `class` to the use `u` of a slot.
fn mark_slot_use(u &SlotUse, whole bool, size int, class RegClass) {
	if !whole {
		u.ok = false
		return
	}
	if !u.seen {
		u.seen = true
		u.size = size
		u.class = class
		return
	}
	if u.class != class || (class != .gp && u.size != size) {
		u.ok = false
	}
}
