$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_greater_than_expression() {
	code := '1 > 2'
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
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.gt)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 1)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_greater_than_equal_expression() {
	code := '3 >= 2'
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
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.ge)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 3)
	assert is_value(ch.constants[const_offset + 1], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_less_than_equal_expression() {
	code := '4 <= 3'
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
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.le)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 4)
	assert is_value(ch.constants[const_offset + 1], 3)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_not_equal_expression() {
	code := '14 != 30'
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
	assert ch.code.len == offset + 14
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 12) == [u8(bytecode.OpCode.eq), u8(bytecode.OpCode.not)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 13, offset + 14) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 14)
	assert is_value(ch.constants[const_offset + 1], 30)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_equal_expression() {
	code := '140 == 300'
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
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.eq)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 140)
	assert is_value(ch.constants[const_offset + 1], 300)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_not_true() {
	code := '!true'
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
	// cpres.vm.disassemble('test_chunk_state_of_not_true'@temp, *ch)
	assert ch.code.len == offset + 4
	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.not)]
	assert ch.code.slice_view(offset + 2, offset + 3) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 3, offset + 4) == [u8(bytecode.OpCode.return)]
	assert ch.constants.len == const_offset

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_complex_boolean_expression() {
	code := '!(5 - 4 > 3 * 2 != !true)' // true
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

	// cpres.vm.disassemble('test_chunk_state_of_complex_boolean_expression ("${code}")'@temp, *ch)

	assert ch.code.len == offset + 30

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.subtract)]
	assert ch.code.slice_view(offset + 11, offset + 16) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 16, offset + 21) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 3)]
	assert ch.code.slice_view(offset + 21, offset + 22) == [u8(bytecode.OpCode.multiply)]
	assert ch.code.slice_view(offset + 22, offset + 23) == [u8(bytecode.OpCode.gt)]
	assert ch.code.slice_view(offset + 23, offset + 24) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 24, offset + 25) == [u8(bytecode.OpCode.not)]
	assert ch.code.slice_view(offset + 25, offset + 26) == [u8(bytecode.OpCode.eq)]
	assert ch.code.slice_view(offset + 26, offset + 27) == [u8(bytecode.OpCode.not)]
	assert ch.code.slice_view(offset + 27, offset + 28) == [u8(bytecode.OpCode.not)]
	assert ch.code.slice_view(offset + 28, offset + 29) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 29, offset + 30) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 4
	assert is_value(ch.constants[const_offset + 0], 5)
	assert is_value(ch.constants[const_offset + 1], 4)
	assert is_value(ch.constants[const_offset + 2], 3)
	assert is_value(ch.constants[const_offset + 3], 2)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true)
	assert cpres.vm.stack_ip == 1
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
