$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_context_in_fn() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'fn foo() int { return context.user_index }; context.user_index = 7; foo()'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_context_in_fn ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	assert offset > 0, 'context init should be present'
	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_context, .constant, .store, .get_global, .call, .pop, .return]

	// NOTE: `foo`'s index in the constants pool depends on `struct context`'s field count
	// and on other Fn constants (e.g. `mem.default_allocator`) that the context init pulls in.
	foo := &bytecode.Fn(nil)
	for c in ch.constants {
		if c.type == .fn && c.as_fn().name == 'foo' {
			foo = c.as_fn()
			break
		}
	}
	assert foo != nil
	// `return context.user_index` reads the field out of the frame's own `context`
	assert ops(&foo.chunk, 0, a) == [bytecode.OpCode.get_context, .load, .return_value]

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 7)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_context_member_get() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'context.user_index'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_context_member_get ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	assert offset > 0, 'context init should be present'
	assert ops(ch, offset, a) == [bytecode.OpCode.get_context, .load, .pop, .return]

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 0)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_context_member_set() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'context.user_index = 42; context.user_index'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_context_member_set ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	assert offset > 0, 'context init should be present'
	assert ops(ch, offset, a) == [bytecode.OpCode.get_context, .constant, .store, .get_context, .load, .pop, .return]

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 42)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_context_method_call() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'context.user_index = 5; context.test_method()'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_context_method_call ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	assert offset > 0, 'context init should be present'
	assert ops(ch, offset, a) == [bytecode.OpCode.get_context, .constant, .store, .get_global, .get_context, .call, .pop, .return]

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 6)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_context_push() {
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	code := 'push_context { context.user_index = 1 }; context.user_index'
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()
	// cpres.vm.disassemble('test_chunk_state_of_context_push ==\n== ${code}'@temp, *ch)

	offset := context_init_offset(ch)
	assert offset > 0, 'context init should be present'
	assert ops(ch, offset, a) == [
		bytecode.OpCode.context_push, .get_context, .constant,
		.store, .context_pop, .get_context,
		.load, .pop, .return,
	]

	cpres.run()
	assert is_value(cpres.vm.stack_last_popped(), 0)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
