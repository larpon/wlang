$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_index_expression_on_array_init() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := '[1, 2, 3][1 + 1]'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_index_expression_on_array_init ==\n== ${code}'@temp, *ch)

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
		.store,
		.get_global,
		.global_addr,
		.global_addr,
		.call,
		.pop,
		.global_addr,
		.constant,
		.store,
		.get_global,
		.global_addr,
		.global_addr,
		.call,
		.pop,
		.global_addr,
		.constant,
		.store,
		.get_global,
		.global_addr,
		.global_addr,
		.call,
		.pop,
		.global_addr,
		.load,
		.constant,
		.constant,
		.add,
		.array_index,
		.load,
		.pop,
		.return,
	]
	assert ch.constants.len == const_offset + 9

	// The injected builtin/module declarations come before the user code.
	assert builtin_end_offset(ch) > 0
	assert builtin_end_offset(ch) <= offset

	assert is_value(ch.constants[const_offset + 4], 1)
	assert is_value(ch.constants[const_offset + 5], 2)
	assert is_value(ch.constants[const_offset + 6], 3)
	assert is_value(ch.constants[const_offset + 7], 1)
	assert is_value(ch.constants[const_offset + 8], 1)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 3)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
