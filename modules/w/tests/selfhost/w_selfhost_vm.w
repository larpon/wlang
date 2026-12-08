$import mem
$import w.bytecode
$import w.bytecode.vm
$import w.types

fn main() {
	arena := mem.make_arena(cap: 8388608)
	al := arena.allocator()

	ts := types.new_types(al)
	memory := vm.new_memory(ts, al)
	machine := vm.make(memory: memory, types_reg: ts, allocator: al)

	tid_int := memory.rt_types.register_type(ts.add_primitive(.int))

	ch := bytecode.new_chunk(al)
	ch.write_op(.constant)
	ch.write_u32(u32(ch.add_constant(bytecode.value_of(2))))
	ch.write_op(.constant)
	ch.write_u32(u32(ch.add_constant(bytecode.value_of(3))))
	ch.write_op(.add)
	ch.write_op(.constant)
	ch.write_u32(u32(ch.add_constant(bytecode.value_of(4))))
	ch.write_op(.multiply)
	ch.write_op(.return_value)
	closure := bytecode.Closure{
		fun: bytecode.Fn{
			arity: 0
			chunk: ch
			name:  '<program>'
		}
	}
	res :: machine.run(closure) or {
		eprintln('run failed: ${err.msg()}')
		exit(1)
		return
	}
	assert machine.errors.len == 0
	assert machine.stack_top().as_int() == 20
	_ = res

	machine.reset()
	ch2 := bytecode.new_chunk(al)
	ch2.write_op(.frame_addr)
	ch2.write_u32(u32(0))
	ch2.write_op(.constant)
	ch2.write_u32(u32(ch2.add_constant(bytecode.value_of(42))))
	ch2.write_op(.store)
	ch2.write_u16(tid_int)
	ch2.write_op(.frame_addr)
	ch2.write_u32(u32(0))
	ch2.write_op(.load)
	ch2.write_u16(tid_int)
	ch2.write_op(.return_value)
	frame_slots := []bytecode.DataSlot{@allocator: al}
	frame_slots << bytecode.DataSlot{
		type_id: tid_int
	}
	fun2 := bytecode.Fn{
		arity:       0
		chunk:       ch2
		name:        '<program>'
		frame_slots: frame_slots
	}
	fun2.compute_frame_layout(&memory.rt_types)
	closure2 := bytecode.Closure{
		fun: fun2
	}
	res2 :: machine.run(closure2) or {
		eprintln('run 2 failed: ${err.msg()}')
		exit(1)
		return
	}
	assert machine.errors.len == 0
	assert machine.stack_top().as_int() == 42
	_ = res2

	machine.reset()
	ch3 := bytecode.new_chunk(al)
	ch3.write_op(.constant)
	ch3.write_u32(u32(ch3.add_constant(bytecode.value_of(1))))
	ch3.write_op(.constant)
	ch3.write_u32(u32(ch3.add_constant(bytecode.value_of(2))))
	ch3.write_op(.lt) // -> true
	jmp_at :: ch3.write_op(.jump_if_false)
	ch3.write_u32(u32(0)) // patched below
	ch3.write_op(.pop)
	ch3.write_op(.constant)
	ch3.write_u32(u32(ch3.add_constant(bytecode.value_of(111))))
	ch3.write_op(.return_value)
	target := ch3.code.len
	ch3.write_op(.pop)
	ch3.write_op(.constant)
	ch3.write_u32(u32(ch3.add_constant(bytecode.value_of(222))))
	ch3.write_op(.return_value)

	ch3.code[jmp_at + 1] = u8((u32(target) >> 24) & 0xff)
	ch3.code[jmp_at + 2] = u8((u32(target) >> 16) & 0xff)
	ch3.code[jmp_at + 3] = u8((u32(target) >> 8) & 0xff)
	ch3.code[jmp_at + 4] = u8(u32(target) & 0xff)
	res3 :: machine.run(bytecode.Closure{
		fun: bytecode.Fn{
			arity: 0
			chunk: ch3
			name:  '<program>'
		}
	}) or {
		eprintln('run 3 failed: ${err.msg()}')
		exit(1)
		return
	}
	assert machine.errors.len == 0
	assert machine.stack_top().as_int() == 111
	_ = res3

	sv := memory.string_value('monkey')
	assert machine.format_value(sv) == 'monkey'
	assert memory.read_string(sv.addr()) == 'monkey'

	sv2 := memory.string_value('monkey')
	assert machine.values_equal(sv, sv2)
	sv3 := memory.string_value('donkey')
	assert !machine.values_equal(sv, sv3)

	println('vm OK')
	arena.free()
}
