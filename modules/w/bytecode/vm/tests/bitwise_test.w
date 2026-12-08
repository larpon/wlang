$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_bitwise_and_expression() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	code := '5 & 3'
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_bitwise_and_expression ==\n== ${code}'@temp, *ch)

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	assert ch.code.len == offset + 13
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.bit_and)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert is_value(ch.constants[const_offset + 0], 5)
	assert is_value(ch.constants[const_offset + 1], 3)

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 1)
}

fn test_chunk_state_of_bitwise_not_expression() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	code := '~5'
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_bitwise_not_expression ==\n== ${code}'@temp, *ch)

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	assert ch.code.len == offset + 8
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 6) == [u8(bytecode.OpCode.bit_not)]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.return)]
	assert is_value(ch.constants[const_offset + 0], 5)

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), -6)
}

fn test_chunk_state_of_mod_expression() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	code := '10 % 3'
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_mod_expression ==\n== ${code}'@temp, *ch)

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	assert ch.code.len == offset + 13
	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 10, offset + 11) == [u8(bytecode.OpCode.mod)]
	assert ch.code.slice_view(offset + 11, offset + 12) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.return)]
	assert is_value(ch.constants[const_offset + 0], 10)
	assert is_value(ch.constants[const_offset + 1], 3)

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 1)
}
