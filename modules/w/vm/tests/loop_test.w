$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_last_popped_values_of_for_loop_statements() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	cpres := compile_program('for j := 10; j > 0; j-- {}', arena.allocator())
	defer {
		cpres.free()
	}
	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), false)
}

fn test_chunk_state_of_classic_for_loop() {
	code := 'for i := 0; i < 10; i++ { i < 10 }'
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

	// cpres.vm.disassemble('test_chunk_state_of_classic_for_loop ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 52

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 8, offset + 11) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 11, offset + 16) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 16, offset + 17) == [u8(bytecode.OpCode.lt)]
	assert ch.code.slice_view(offset + 17, offset + 18) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 22, offset + 23) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 23, offset + 26) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 26, offset + 31) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 31, offset + 32) == [u8(bytecode.OpCode.lt)]
	assert ch.code.slice_view(offset + 32, offset + 33) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 33, offset + 36) == [u8(bytecode.OpCode.get_global), 0, base]
	assert ch.code.slice_view(offset + 36, offset + 41) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 3)]
	assert ch.code.slice_view(offset + 41, offset + 42) == [u8(bytecode.OpCode.add)]
	assert ch.code.slice_view(offset + 42, offset + 45) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 45, offset + 46) == [u8(bytecode.OpCode.loop)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 50, offset + 51) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 51, offset + 52) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 4
	assert is_value(ch.constants[const_offset + 0], 0)
	assert is_value(ch.constants[const_offset + 1], 10)
	assert is_value(ch.constants[const_offset + 2], 10)
	assert is_value(ch.constants[const_offset + 3], 1)
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_for_while_style_loop() {
	code := 'i := 0; for i < 10 { i < 10; i++ }'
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
	// cpres.vm.disassemble('test_chunk_state_of_for_while_style_loop ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 52

	// The user globals slot index (lo byte of the u16 big-endian operand; hi byte is 0)
	user_globals_lo :: ch.code[offset + 7]

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, user_globals_lo]
	assert ch.code.slice_view(offset + 8, offset + 11) == [u8(bytecode.OpCode.get_global), 0, user_globals_lo]
	assert ch.code.slice_view(offset + 11, offset + 16) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 16, offset + 17) == [u8(bytecode.OpCode.lt)]
	assert ch.code.slice_view(offset + 17, offset + 18) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 22, offset + 23) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 23, offset + 26) == [u8(bytecode.OpCode.get_global), 0, user_globals_lo]
	assert ch.code.slice_view(offset + 26, offset + 31) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 31, offset + 32) == [u8(bytecode.OpCode.lt)]
	assert ch.code.slice_view(offset + 32, offset + 33) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 33, offset + 36) == [u8(bytecode.OpCode.get_global), 0, user_globals_lo]
	assert ch.code.slice_view(offset + 36, offset + 41) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 3)]
	assert ch.code.slice_view(offset + 41, offset + 42) == [u8(bytecode.OpCode.add)]
	assert ch.code.slice_view(offset + 42, offset + 45) == [u8(bytecode.OpCode.set_global), 0, user_globals_lo]
	assert ch.code.slice_view(offset + 45, offset + 46) == [u8(bytecode.OpCode.loop)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 50, offset + 51) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 51, offset + 52) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 4
	assert is_value(ch.constants[const_offset + 0], 0)
	assert is_value(ch.constants[const_offset + 1], 10)
	assert is_value(ch.constants[const_offset + 2], 10)
	assert is_value(ch.constants[const_offset + 3], 1)
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), false)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_infinite_for_loop_with_break() {
	code := 'for { break }'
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

	// cpres.vm.disassemble('test_chunk_state_of_infinite_for_loop_with_break ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 19

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.loop)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 17, offset + 18) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset
	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), true) // the de-sugared `true` in `for true {`
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_for_loop_with_continue() {
	code := 'for { continue }'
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

	// cpres.vm.disassemble('test_chunk_state_of_for_loop_with_continue ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 19

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 8) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.loop)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 17, offset + 18) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset

	// Infinite loop, so we do not run the code
	// cpres.run()
	//
	// assert is_value(cpres.vm.stack_last_popped(), true) // the de-sugared `true` in `for true {`
	// assert cpres.is_program(cpres.vm.stack_pop())
	// assert cpres.vm.stack_ip == 0
}
