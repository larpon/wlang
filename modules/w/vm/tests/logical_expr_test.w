$test {
	backends: c // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_logical_or_expression_1() {
	code := 'false || true'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_logical_or_expression_1 ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 10

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.false)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_true)] //, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 8, offset + 9) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 9, offset + 10) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 0
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_logical_or_expression_2() {
	code := 'true || true'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_logical_or_expression_2 ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 10

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_true)] //, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 8, offset + 9) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 9, offset + 10) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 0
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_logical_or_expression_3() {
	code := 'false || false'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_logical_or_expression_3 ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 10

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.false)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_true)] //, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.false)]
	assert ch.code.slice_view(offset + 8, offset + 9) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 9, offset + 10) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 0
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_1() {
	code := 'false && true'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_logical_and_expression_1 ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 10

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.false)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] //, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 8, offset + 9) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 9, offset + 10) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 0
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_2() {
	code := 'true && true'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_logical_and_expression_2 ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 10

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] //, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 8, offset + 9) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 9, offset + 10) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 0
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_3() {
	code := 'false && false'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program(code, arena.allocator())
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_logical_and_expression_3 ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 10

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.false)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] //, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.false)]
	assert ch.code.slice_view(offset + 8, offset + 9) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 9, offset + 10) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 0
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
