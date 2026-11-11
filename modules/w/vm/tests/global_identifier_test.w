$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_last_popped_values_of_global_declared_idents() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert is_value(last_popped('x := 5 * 5; if x > 10 { y := x * 2; y }', a), 50)
}

fn test_chunk_state_of_two_mutable_global_idents() {
	code := 'one := 1; two := 2; one; two'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	base :: user_globals_offset(ch)

	// cpres.vm.disassemble('test_chunk_state_of_two_mutable_global_idents ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 25

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 8, offset + 13) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 13, offset + 16) == [u8(bytecode.OpCode.set_global), 0, base + 1]
	assert ch.code.slice_view(offset + 16, offset + 19) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 19, offset + 20) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 20, offset + 23) == [u8(bytecode.OpCode.get_global), 0, base + 1]
	assert ch.code.slice_view(offset + 23, offset + 24) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 24, offset + 25) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 1)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 2)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_mutable_global_ident() {
	code := 'one := 1; one'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	base :: user_globals_offset(ch)

	// cpres.vm.disassemble('test_chunk_state_of_mutable_global_ident ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 13

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 8, offset + 11) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 1
	assert is_value(ch.constants[const_offset + 0], 1)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 1)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_two_mutable_global_idents_with_tail_literal_expression() {
	code := 'one := 1; two := one; two'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	base :: user_globals_offset(ch)

	// cpres.vm.disassemble('test_chunk_state_of_two_mutable_global_idents_with_tail_literal_expression ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 19

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 8, offset + 11) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 11, offset + 14) == [u8(bytecode.OpCode.set_global), 0, base + 1]
	assert ch.code.slice_view(offset + 14, offset + 17) == [u8(bytecode.OpCode.get_global), 0, base + 1]
	assert ch.code.slice_view(offset + 17, offset + 18) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 1
	assert is_value(ch.constants[const_offset + 0], 1)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 1)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_two_mutable_global_idents_with_tail_expression() {
	code := 'one := 21; two := one; one + two'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	base :: user_globals_offset(ch)

	// cpres.vm.disassemble('test_chunk_state_of_two_mutable_global_idents_with_tail_expression ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 23

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 8, offset + 11) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 11, offset + 14) == [u8(bytecode.OpCode.set_global), 0, base + 1]
	assert ch.code.slice_view(offset + 14, offset + 17) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 17, offset + 20) == [u8(bytecode.OpCode.get_global), 0, base + 1]
	assert ch.code.slice_view(offset + 20, offset + 21) == [u8(bytecode.OpCode.add)]
	assert ch.code.slice_view(offset + 21, offset + 22) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 22, offset + 23) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 1
	assert is_value(ch.constants[const_offset + 0], 21)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 42)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
