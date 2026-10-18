$test {
	backends: c // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_struct_with_one_field() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int}; s :: Struct{}; s'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_with_one_field ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr, .zero, .frame_addr, .dup,
		.constant, .store, .load, .store,
		.global_addr, .load, .pop, .return,
	]
	assert ch.constants.len == const_offset + 1

	cpres.run()
	assert cpres.vm.format_value(cpres.vm.stack_last_popped()) == 'Struct {\n  f1: 0\n}'
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_init() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_with_one_field_one_init ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr, .zero, .frame_addr, .dup,
		.constant, .store, .load, .store,
		.global_addr, .load, .pop, .return,
	]
	assert ch.constants.len == const_offset + 1

	cpres.run()
	assert cpres.vm.format_value(cpres.vm.stack_last_popped()) == 'Struct {\n  f1: 1\n}'
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_struct_with_two_fields_one_init() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int f2 string}; s :: Struct{f1: 1}; s'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_with_two_fields_one_init ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr, .zero, .frame_addr, .dup,
		.constant, .store, .dup, .field,
		.constant, .store, .load, .store,
		.global_addr, .load, .pop, .return,
	]
	assert ch.constants.len == const_offset + 2

	cpres.run()
	assert cpres.vm.format_value(cpres.vm.stack_last_popped()) == 'Struct {\n  f1: 1\n  f2: \'\'\n}'
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_struct_member_get_access() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s.f1'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_member_get_access ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr,
		.zero,
		.frame_addr,
		.dup,
		.constant,
		.store,
		.load,
		.store,
		.global_addr,
		.load,
		.load,
		.pop,
		.return,
	]
	assert ch.constants.len == const_offset + 1

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 1)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_access() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int}; s := Struct{}; s.f1 = 1; s.f1'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_with_one_field_access ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.global_addr,
		.zero,
		.frame_addr,
		.dup,
		.constant,
		.store,
		.load,
		.store,
		.global_addr,
		.load,
		.constant,
		.store,
		.global_addr,
		.load,
		.load,
		.pop,
		.return,
	]
	assert ch.constants.len == const_offset + 2

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 1)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.closure, .set_global, .global_addr, .zero,
		.frame_addr, .dup, .constant, .store,
		.load, .store, .global_addr, .load,
		.load, .pop, .get_global, .global_addr,
		.load, .call, .pop, .return,
	]
	assert ch.constants.len == const_offset + 2

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 42)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_method_use() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'struct Struct{f1 int = 42}; fn (s Struct) m1() int { return s.f1 }; st :: Struct{}; st.f1; st.m1()'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_struct_with_one_field_one_method_use ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	const_offset := context_init_constants_count(ch)
	assert ops(ch, offset, a) == [
		bytecode.OpCode.closure, .set_global, .global_addr, .zero,
		.frame_addr, .dup, .constant, .store,
		.load, .store, .global_addr, .load,
		.load, .pop, .get_global, .global_addr,
		.load, .call, .pop, .return,
	]
	assert ch.constants.len == const_offset + 2

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 42)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
