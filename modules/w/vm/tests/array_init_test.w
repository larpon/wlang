$test {
	backends: c // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_array_init_expression() {
	code := '[1, 2, 3]'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}

	offset := context_init_offset(cpres.chunk())
	const_offset := context_init_constants_count(cpres.chunk())

	// cpres.vm.disassemble('test_chunk_state_of_array_init_expression ==\n== ${code}'@temp, *cpres.chunk())

	ch := cpres.chunk()

	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr, .get_global,
		.constant, .constant,
		.constant, .constant,
		.call, .store,
		.global_addr, .constant,
		.store, .get_global,
		.global_addr, .global_addr,
		.call, .pop,
		.global_addr, .constant,
		.store, .get_global,
		.global_addr, .global_addr,
		.call, .pop,
		.global_addr, .constant,
		.store, .get_global,
		.global_addr, .global_addr,
		.call, .pop,
		.global_addr, .load,
		.pop, .return,
	]
	assert ch.constants.len == const_offset + 7

	// Injected builtin/module declarations are at [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert just the marker exists and it *precedes* user code.
	assert builtin_end_offset(ch) > 0
	assert builtin_end_offset(ch) <= offset

	// 0018 (elem_type arg to __new_array)

	assert is_value(ch.constants[const_offset + 0], 0)
	assert is_value(ch.constants[const_offset + 1], 3)
	assert is_value(ch.constants[const_offset + 4], 1)
	assert is_value(ch.constants[const_offset + 5], 2)
	assert is_value(ch.constants[const_offset + 6], 3)

	cpres.run()

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_expressions_in_array_init_expression() {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}

	offset := context_init_offset(cpres.chunk())
	const_offset := context_init_constants_count(cpres.chunk())

	// cpres.vm.disassemble('test_chunk_state_of_expressions_in_array_init_expression ==\n== ${code}'@temp, *cpres.chunk())

	ch := cpres.chunk()
	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr,
		.get_global,
		.constant,
		.constant,
		.constant,
		.constant,
		.call,
		.store,
		.global_addr,
		.constant,
		.constant,
		.add,
		.store,
		.get_global,
		.global_addr,
		.global_addr,
		.call,
		.pop,
		.global_addr,
		.constant,
		.constant,
		.subtract,
		.store,
		.get_global,
		.global_addr,
		.global_addr,
		.call,
		.pop,
		.global_addr,
		.constant,
		.constant,
		.multiply,
		.store,
		.get_global,
		.global_addr,
		.global_addr,
		.call,
		.pop,
		.global_addr,
		.load,
		.pop,
		.return,
	]
	assert ch.constants.len == const_offset + 10

	// Injected builtin/module declarations are at [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert just the marker exists and it *precedes* user code.
	assert builtin_end_offset(ch) > 0
	assert builtin_end_offset(ch) <= offset

	// 0018 (elem_type arg to __new_array)

	assert is_value(ch.constants[const_offset + 4], 1)
	assert is_value(ch.constants[const_offset + 5], 2)
	assert is_value(ch.constants[const_offset + 6], 3)
	assert is_value(ch.constants[const_offset + 7], 4)
	assert is_value(ch.constants[const_offset + 8], 5)
	assert is_value(ch.constants[const_offset + 9], 6)

	cpres.run()

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_empty_array_init_expression() {
	code := '[]int{}'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}

	offset := context_init_offset(cpres.chunk())
	const_offset := context_init_constants_count(cpres.chunk())

	// cpres.vm.disassemble('test_chunk_state_of_empty_array_init_expression ==\n== ${code}'@temp, *cpres.chunk())

	ch := cpres.chunk()

	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr, .get_global, .constant, .constant, .constant, .constant,
		.call, .store, .global_addr, .load, .pop, .return,
	]
	assert ch.constants.len == const_offset + 4

	assert is_value(ch.constants[const_offset + 0], 0) // len
	assert is_value(ch.constants[const_offset + 1], 0) // cap

	cpres.run()

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
