$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_last_popped_values_of_if_else_stmts() {
	// 'if 1 { 10 }':                               10 // TODO: type mismatch error
	// 'if ((if false { 10 } else { 20 })) { 10 } else { 20 }': 10 // TODO: type mismatch error
	cases :: #{
		'if true { 10 }': 10
		'if true { 10 } else { 20 }': 10
		'if false { 10 } else { 20 }': 20
		'if 1 < 2 { 10 }': 10
		'if 1 < 2 { 10 } else { 20 }': 10
		'if 1 > 2 { 10 } else { 20 }': 20
		'if (1 < 2) { 10 }': 10
		'if (1 < 2) { 10 } else { 20 }': 10
		'if (1 > 2) { 10 } else { 20 }': 20
		'if ((if false { false } else { true })) { 10 } else { 20 }': 10
	}

	for code, value in cases {
		arena := mem.make_arena(cap: c_arena_cap)
		cpres := compile_program(code, arena.allocator())
		cpres.run()
		assert is_value(cpres.vm.stack_last_popped(), value), code
		cpres.free()
		arena.free()
	}

	for code in ['if 1 > 2 { 10 }', 'if false { 10 }', 'if false { 10 } else if false { 20 }'] {
		arena := mem.make_arena(cap: c_arena_cap)
		cpres := compile_program(code, arena.allocator())
		cpres.run()
		assert is_value(cpres.vm.stack_last_popped(), false), code
		cpres.free()
		arena.free()
	}
}

fn test_chunk_state_for_if_tail_expr() {
	code := 'if true { 10 } 3333'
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

	// cpres.vm.disassemble('test_chunk_state_for_if_tail_expr ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 26
	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 12) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 13, offset + 14) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 19, offset + 24) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 24, offset + 25) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 25, offset + 26) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 10)
	assert is_value(ch.constants[const_offset + 1], 3333)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 3333)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_for_if_else_tail_expr() {
	code := 'if true { 10 } else { 20 } 3333'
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

	// cpres.vm.disassemble('test_chunk_state_for_if_else_tail_expr ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 32

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 12) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 13, offset + 14) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 19, offset + 24) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 24, offset + 25) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 25, offset + 30) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 30, offset + 31) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 31, offset + 32) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 3
	assert is_value(ch.constants[const_offset + 0], 10)
	assert is_value(ch.constants[const_offset + 1], 20)
	assert is_value(ch.constants[const_offset + 2], 3333)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 3333)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_if_with_else_if_branches_and_tail_expression() {
	code := 'if true { 10 } else if true { 20 } 3333'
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

	// cpres.vm.disassemble('test_chunk_state_of_if_with_else_if_branches_and_tail_expression ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 45

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 12) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 13, offset + 14) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 19, offset + 20) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 20, offset + 21) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 25, offset + 26) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 26, offset + 31) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 31, offset + 32) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 32, offset + 33) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 37, offset + 38) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 38, offset + 43) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 43, offset + 44) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 44, offset + 45) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 3
	assert is_value(ch.constants[const_offset + 0], 10)
	assert is_value(ch.constants[const_offset + 1], 20)
	assert is_value(ch.constants[const_offset + 2], 3333)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 3333)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_if_with_else_if_branches_an_else_and_tail_expression() {
	// Tests that the second "else if true" branch is not evaluated since the first branch is `true`
	code := 'if true { 10 } else if true { 20 } else { 30 } 3333'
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

	// cpres.vm.disassemble('test_chunk_state_of_if_with_else_if_branches_an_else_and_tail_expression ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 51

	assert ch.code.slice_view(offset + 0, offset + 1) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 1, offset + 2) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 6, offset + 7) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 7, offset + 12) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 12, offset + 13) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 13, offset + 14) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 18, offset + 19) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 19, offset + 20) == [u8(bytecode.OpCode.true)]
	assert ch.code.slice_view(offset + 20, offset + 21) == [u8(bytecode.OpCode.jump_if_false)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 25, offset + 26) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 26, offset + 31) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	assert ch.code.slice_view(offset + 31, offset + 32) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 32, offset + 33) == [u8(bytecode.OpCode.jump)] // , X, X, X, X]
	assert ch.code.slice_view(offset + 37, offset + 38) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 38, offset + 43) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 2)]
	assert ch.code.slice_view(offset + 43, offset + 44) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 44, offset + 49) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 3)]
	assert ch.code.slice_view(offset + 49, offset + 50) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 50, offset + 51) == [u8(bytecode.OpCode.return)]

	assert ch.constants.len == const_offset + 4
	assert is_value(ch.constants[const_offset + 0], 10)
	assert is_value(ch.constants[const_offset + 1], 20)
	assert is_value(ch.constants[const_offset + 2], 30)
	assert is_value(ch.constants[const_offset + 3], 3333)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 3333)
	assert cpres.is_program(cpres.vm.stack_pop()) // function call
	assert cpres.vm.stack_ip == 0
}
