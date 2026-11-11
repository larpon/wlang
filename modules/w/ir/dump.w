// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import strings

// dump returns the text of the IR of `f` (`-d jit_dump`).
pub fn (f &Func) dump() string {
	b := strings.new_builder(4096, f.allocator)
	b.writeln('fn ${f.name} (ret ${f.ret_kind}, ${f.params.len} params, ${f.slots.len} slots, ${f.classes.len} regs)')
	for i, s in f.slots {
		b.writeln('  slot ${i}: ${s.size} bytes, align ${s.align}')
	}
	for inst in f.insts {
		b.write_string('  ${inst.op}')
		if inst.dst >= 0 {
			b.write_string(' r${inst.dst}:${f.classes[inst.dst]} =')
		}
		if inst.a >= 0 {
			b.write_string(' r${inst.a}')
		}
		if inst.b >= 0 {
			b.write_string(', r${inst.b}')
		}
		b.write_string(' imm=${inst.imm} aux=${inst.aux}')
		if inst.op == .call {
			c := f.calls[inst.aux]
			b.write_string(' ${c.kind} fn=${c.fn_index} target=r${c.target_reg} ret=${c.ret_kind} r${c.ret_reg} args:')
			for arg in c.args {
				b.write_string(' r${arg.reg}:${arg.kind}')
				if arg.kind == .mem {
					b.write_string('(${arg.agg.size}${if arg.agg.in_memory { 'm' } else { '' }})')
				}
			}
		}
		b.writeln('')
	}
	return b.clone(f.allocator)
}
