$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_number_literal() {
	code := '1'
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
	assert ch.code.len == offset + 7
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 6) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 1
	assert is_value(ch.constants[const_offset + 0], 1)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 1)
	assert cpres.is_program(cpres.vm.stack_top())
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_negate_op_literal() {
	code := '-1'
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
	// cpres.vm.disassemble('test_chunk_state_of_negate_op_literal'@temp, *ch)

	assert ch.code.len == offset + 8
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 6) == [u8(bytecode.OpCode.negate)]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 1
	assert is_value(ch.constants[const_offset + 0], 1)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), -1)
	assert cpres.is_program(cpres.vm.stack_top())
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_number_literal_2() {
	code := '2'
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
	assert ch.code.len == offset + 7
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 6) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 1
	assert is_value(ch.constants[const_offset + 0], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 2)
	assert cpres.is_program(cpres.vm.stack_top())
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_addition_expression() {
	code := '1 + 2'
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
	assert ch.code.len == offset + 13
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.add)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 1)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 3)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_subtraction_expression() {
	code := '4 - 2'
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
	assert ch.code.len == offset + 13
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.subtract)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 4)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 2)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_multiplication_expression() {
	code := '2 * 3'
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
	assert ch.code.len == offset + 13
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.multiply)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 2)
	assert is_value(ch.constants[const_offset + 1], 3)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 6)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_division_expression() {
	code := '14 / 2'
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
	assert ch.code.len == offset + 13
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.divide)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 14)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 7)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_negation_expression() {
	code := '-(1 + 2)'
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
	// cpres.vm.disassemble('test_chunk_state_of_negation_expression'@temp, *ch)
	assert ch.code.len == offset + 14
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.add)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.negate)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 13, offset + 14) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 1)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), -3)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
