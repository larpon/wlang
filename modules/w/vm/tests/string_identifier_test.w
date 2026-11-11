$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_string_literal_expressions() {
	code := '"monkey"'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_of_string_literal_expressions ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.constant, .pop, .return]

	assert ch.constants.len == const_offset + 1
	assert cpres.vm.format_value(ch.constants[const_offset + 0]) == 'monkey'
	cpres.run()

	assert cpres.vm.format_value(cpres.vm.stack_last_popped()) == 'monkey'
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
