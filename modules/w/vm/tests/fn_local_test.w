$test {
	backends: c // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_last_popped_values_of_various_functions() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	program_1 := 'global_seed :: 50
minus_one :: fn() int {
  num := 1
  return global_seed - num
}

minus_two :: fn() int {
  num := 2
  return global_seed - num
}
minus_one() + minus_two()'
	program_2 := 'global_seed :: 50
minus_one :: fn() int {
  num := 0
  { num = num + 1 }
  return global_seed - num
}

minus_two :: fn() int {
  num := 1
  { num = num + 1 }
  return global_seed - num
}
minus_one() + minus_two()'
	program_4 := 'one_and_two :: fn() int { one := 1; two := 2; return one + two }; one_and_two();'
	program_5 := 'one_and_two :: fn() int { one := 1; two := 2; return one + two };
three_and_four :: fn() int { three := 3; four :: 4; return three + four };
one_and_two() + three_and_four()'
	program_6 := 'first_foobar :: fn() int { foobar := 50; return foobar }
second_foobar :: fn() int { foobar :: 100; return foobar }
first_foobar() + second_foobar()'
	assert is_value(last_popped(program_1, a), 97)
	assert is_value(last_popped(program_2, a), 97)
	assert is_value(last_popped('one :: fn() int { x := 1; return x }; one()', a), 1)
	assert is_value(last_popped('fn one() int { x := 1; return x }; one()', a), 1)
	assert is_value(last_popped(program_4, a), 3)
	assert is_value(last_popped(program_5, a), 10)
	assert is_value(last_popped(program_6, a), 150)
}

fn test_chunk_state_local_variable_scope_1() {
	code := 'num :: 55; fn n() { num }
n()'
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
	const_offset := context_init_constants_count(ch)
	base := user_globals_offset(ch)

	// cpres.vm.disassemble('test_chunk_state_local_variable_scope_1 ==\n== ${code}'@temp, *ch)

	assert ops(ch, 0, a) == [
		bytecode.OpCode.constant,
		.set_global,
		.constant,
		.set_global,
		.constant,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.constant,
		.cast,
		.set_global,
		.closure,
		.set_global,
		.closure,
		.set_global,
		.builtin_end,
		.get_context,
		.zero,
		.frame_addr,
		.dup,
		.constant,
		.store,
		.dup,
		.field,
		.nil,
		.store,
		.dup,
		.field,
		.closure,
		.call,
		.store,
		.dup,
		.field,
		.closure,
		.call,
		.store,
		.dup,
		.field,
		.closure,
		.call,
		.store,
		.load,
		.store,
		.context_init_end,
		.constant,
		.set_global,
		.closure,
		.set_global,
		.get_global,
		.call,
		.pop,
		.return,
	]

	bf := ch.constants[const_offset + 1].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_local_variable_scope_1 ==\n== num'@temp, bf.chunk)

		assert bf.chunk.code.len == 5

		assert bf.chunk.code.slice_view(0, 3) == [u8(bytecode.OpCode.get_global), 0, base]
		assert bf.chunk.code.slice_view(3, 4) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(4, 5) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert ch.constants.len == const_offset + 2
	assert is_value(ch.constants[const_offset + 0], 55)
	assert ch.constants[const_offset + 1].as_fn() == bf

	cpres.run()

	// `n()` returns nil, so the last popped value is nil
	assert is_value(cpres.vm.stack_last_popped(), bytecode.c_nil_value)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_2() {
	code := 'fn n() { num := 55; num }
n()'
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
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_local_variable_scope_2 ==\n== ${code}'@temp, *ch)

	assert ops(ch, 0, a) == [
		bytecode.OpCode.constant, .set_global, .constant,
		.set_global, .constant, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.closure, .set_global, .closure,
		.set_global, .builtin_end, .get_context,
		.zero, .frame_addr, .dup,
		.constant, .store, .dup,
		.field, .nil, .store,
		.dup, .field, .closure,
		.call, .store, .dup,
		.field, .closure, .call,
		.store, .dup, .field,
		.closure, .call, .store,
		.load, .store, .context_init_end,
		.closure, .set_global, .get_global,
		.call, .pop, .return,
	]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_local_variable_scope_2 ==\n== num := 55; num'@temp, bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 8) == [u8(bytecode.OpCode.set_local), 0, 0]
		assert bf.chunk.code.slice_view(8, 11) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(11, 12) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(12, 13) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 1
		assert is_value(bf.chunk.constants[0], 55)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	// `n()` returns nil, so the last popped value is nil
	assert is_value(cpres.vm.stack_last_popped(), bytecode.c_nil_value)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_3() {
	code := 'fn n() { a := 55; b := 77; a + b }
n()'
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
	const_offset := context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_local_variable_scope_3 ==\n== ${code}'@temp, *ch)

	assert ops(ch, 0, a) == [
		bytecode.OpCode.constant, .set_global, .constant,
		.set_global, .constant, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.constant, .cast, .set_global,
		.closure, .set_global, .closure,
		.set_global, .builtin_end, .get_context,
		.zero, .frame_addr, .dup,
		.constant, .store, .dup,
		.field, .nil, .store,
		.dup, .field, .closure,
		.call, .store, .dup,
		.field, .closure, .call,
		.store, .dup, .field,
		.closure, .call, .store,
		.load, .store, .context_init_end,
		.closure, .set_global, .get_global,
		.call, .pop, .return,
	]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_local_variable_scope_3 ==\n== a := 55; b := 77; a + b'@temp, bf.chunk)

		assert bf.chunk.code.len == 25

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 8) == [u8(bytecode.OpCode.set_local), 0, 0]
		assert bf.chunk.code.slice_view(8, 13) == [u8(bytecode.OpCode.constant), 0, 0, 0, 1]
		assert bf.chunk.code.slice_view(13, 16) == [u8(bytecode.OpCode.set_local), 0, 1]
		assert bf.chunk.code.slice_view(16, 19) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(19, 22) == [u8(bytecode.OpCode.get_local), 0, 1]
		assert bf.chunk.code.slice_view(22, 23) == [u8(bytecode.OpCode.add)]
		assert bf.chunk.code.slice_view(23, 24) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(24, 25) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert is_value(bf.chunk.constants[0], 55)
		assert is_value(bf.chunk.constants[1], 77)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	// `n()` returns nil, so the last popped value is nil
	assert is_value(cpres.vm.stack_last_popped(), bytecode.c_nil_value)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
