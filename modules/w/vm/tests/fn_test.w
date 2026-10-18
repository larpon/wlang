$test {
	backends: c // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_of_short_decl_function_with_body_with_return() {
	// `b := a` references `a` so `a` is not unused/removed
	code := 'fn a() int { return 5 + 10 }\nb := a'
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

	// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_body_with_return ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 16

	assert ch.code.slice_view(offset + 0, offset + 6) == [u8(bytecode.OpCode.closure), 0, 0, 0, u8(const_offset + 0), 0]
	glob_slot_lo := ch.code[offset + 8]
	assert ch.code.slice_view(offset + 6, offset + 9) == [u8(bytecode.OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := ch.code[offset + 11]
	assert ch.code.slice_view(offset + 9, offset + 12) == [u8(bytecode.OpCode.get_global), 0, ref_slot_lo]
	b_slot_lo := ch.code[offset + 14]
	assert ch.code.slice_view(offset + 12, offset + 15) == [u8(bytecode.OpCode.set_global), 0, b_slot_lo]
	assert ch.code.slice_view(offset + 15, offset + 16) == [u8(bytecode.OpCode.return)]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_body_with_return ==\n== return 5 + 10'@temp, bf.chunk)

		assert bf.chunk.code.len == 12

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, 1]
		assert bf.chunk.code.slice_view(10, 11) == [u8(bytecode.OpCode.add)]
		assert bf.chunk.code.slice_view(11, 12) == [u8(bytecode.OpCode.return_value)]

		assert bf.chunk.constants.len == 2
		assert is_value(bf.chunk.constants[0], 5)
		assert is_value(bf.chunk.constants[1], 10)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert cpres.is_closure_of(cpres.vm.stack_last_popped(), bf)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_body() {
	// `b := a` references `a` so `a` is not unused/removed
	code := 'fn a() { 5 + 10 }\nb := a'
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

	// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_body ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 16

	assert ch.code.slice_view(offset + 0, offset + 6) == [u8(bytecode.OpCode.closure), 0, 0, 0, u8(const_offset + 0), 0]
	glob_slot_lo := ch.code[offset + 8]
	assert ch.code.slice_view(offset + 6, offset + 9) == [u8(bytecode.OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := ch.code[offset + 11]
	assert ch.code.slice_view(offset + 9, offset + 12) == [u8(bytecode.OpCode.get_global), 0, ref_slot_lo]
	b_slot_lo := ch.code[offset + 14]
	assert ch.code.slice_view(offset + 12, offset + 15) == [u8(bytecode.OpCode.set_global), 0, b_slot_lo]
	assert ch.code.slice_view(offset + 15, offset + 16) == [u8(bytecode.OpCode.return)]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_body ==\n== 5 + 10'@temp, bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 10) == [u8(bytecode.OpCode.constant), 0, 0, 0, 1]
		assert bf.chunk.code.slice_view(10, 11) == [u8(bytecode.OpCode.add)]
		assert bf.chunk.code.slice_view(11, 12) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(12, 13) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert is_value(bf.chunk.constants[0], 5)
		assert is_value(bf.chunk.constants[1], 10)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert cpres.is_closure_of(cpres.vm.stack_last_popped(), bf)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_multi_stmt_body() {
	// `b := a` references `a` so `a` is not unused/removed
	code := 'fn a() { 1; 2 }\nb := a'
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

	// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_multi_stmt_body ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 16

	assert ch.code.slice_view(offset + 0, offset + 6) == [u8(bytecode.OpCode.closure), 0, 0, 0, u8(const_offset + 0), 0]
	glob_slot_lo := ch.code[offset + 8]
	assert ch.code.slice_view(offset + 6, offset + 9) == [u8(bytecode.OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := ch.code[offset + 11]
	assert ch.code.slice_view(offset + 9, offset + 12) == [u8(bytecode.OpCode.get_global), 0, ref_slot_lo]
	b_slot_lo := ch.code[offset + 14]
	assert ch.code.slice_view(offset + 12, offset + 15) == [u8(bytecode.OpCode.set_global), 0, b_slot_lo]
	assert ch.code.slice_view(offset + 15, offset + 16) == [u8(bytecode.OpCode.return)]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_multi_stmt_body ==\n== 1; 2'@temp, bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 6) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(6, 11) == [u8(bytecode.OpCode.constant), 0, 0, 0, 1]
		assert bf.chunk.code.slice_view(11, 12) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(12, 13) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert is_value(bf.chunk.constants[0], 1)
		assert is_value(bf.chunk.constants[1], 2)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert cpres.is_closure_of(cpres.vm.stack_last_popped(), bf)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_empty_body() {
	// `b := a` references `a` so `a` is not unused/removed
	code := 'fn a() {}\nb := a'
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

	// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_empty_body ==\n== ${code}'@temp, *ch)

	assert ch.code.len == offset + 16

	assert ch.code.slice_view(offset + 0, offset + 6) == [u8(bytecode.OpCode.closure), 0, 0, 0, u8(const_offset + 0), 0]
	glob_slot_lo := ch.code[offset + 8]
	assert ch.code.slice_view(offset + 6, offset + 9) == [u8(bytecode.OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := ch.code[offset + 11]
	assert ch.code.slice_view(offset + 9, offset + 12) == [u8(bytecode.OpCode.get_global), 0, ref_slot_lo]
	b_slot_lo := ch.code[offset + 14]
	assert ch.code.slice_view(offset + 12, offset + 15) == [u8(bytecode.OpCode.set_global), 0, b_slot_lo]
	assert ch.code.slice_view(offset + 15, offset + 16) == [u8(bytecode.OpCode.return)]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_short_decl_function_with_empty_body ==\n== <empty func>'@temp, bf.chunk)

		assert bf.chunk.code.len == 1
		assert bf.chunk.code.slice_view(0, 1) == [u8(bytecode.OpCode.return)]
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert cpres.is_closure_of(cpres.vm.stack_last_popped(), bf)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_last_popped_values_of_functions_with_various_arguments() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	assert is_value(last_popped('one_arg :: fn(a int) { return a }; one_arg(24)', a), 24)
	assert is_value(last_popped('one_arg :: fn(a int) { return a + 1 }; one_arg(24)', a), 25)
}

fn test_chunk_state_one_arg_no_body() {
	code := 'one_arg :: fn(a int) {}; one_arg(24)'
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

	// cpres.vm.disassemble('test_chunk_state_one_arg_no_body ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .constant, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_one_arg_no_body ==\n== <empty body>'@temp, bf.chunk)

		assert bf.chunk.code.len == 1

		assert bf.chunk.code.slice_view(0, 1) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert ch.constants.len == const_offset + 2

	assert ch.constants[const_offset + 0].as_fn() == bf
	assert is_value(ch.constants[const_offset + 1], 24)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), bytecode.c_nil_value) // void function call exprs leaves a nil on the stack (like all other exprs)
	assert cpres.vm.stack_ip == 1

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_multiple_args_no_body() {
	code := 'many_arg :: fn(a int, b int, c int) {}; many_arg(24, 25, 26)'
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

	// cpres.vm.disassemble('test_chunk_state_multiple_args_no_body ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .constant, .constant, .constant, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_multiple_args_no_body ==\n== <empty body>'@temp, bf.chunk)

		assert bf.chunk.code.len == 1

		assert bf.chunk.code.slice_view(0, 1) == [u8(bytecode.OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert ch.constants.len == const_offset + 4

	assert ch.constants[const_offset + 0].as_fn() == bf
	assert is_value(ch.constants[const_offset + 1], 24)
	assert is_value(ch.constants[const_offset + 2], 25)
	assert is_value(ch.constants[const_offset + 3], 26)

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), bytecode.c_nil_value) // void function call exprs leaves a nil on the stack (like all other exprs)
	assert cpres.vm.stack_ip == 1

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_one_arg_with_body() {
	code := 'one_arg :: fn(a int) { return a }; one_arg(24)'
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

	// cpres.vm.disassemble('test_chunk_state_one_arg_with_body ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .constant, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_one_arg_with_body ==\n== return a'@temp, bf.chunk)

		assert bf.chunk.code.len == 4

		assert bf.chunk.code.slice_view(0, 3) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(3, 4) == [u8(bytecode.OpCode.return_value)]

		assert bf.chunk.constants.len == 0
	}

	assert ch.constants.len == const_offset + 2

	assert ch.constants[const_offset + 0].as_fn() == bf
	assert is_value(ch.constants[const_offset + 1], 24)

	cpres.run()

	cpres.vm.stack_dump()
	assert is_value(cpres.vm.stack_last_popped(), 24)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_multiple_args_with_body() {
	code := 'many_arg :: fn(a int, b int, c int) int { a; b; return c }; many_arg(24, 25, 26)'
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

	// cpres.vm.disassemble('test_chunk_state_multiple_args_with_body ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .constant, .constant, .constant, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_multiple_args_with_body ==\n== return a'@temp, bf.chunk)

		assert bf.chunk.code.len == 12

		assert bf.chunk.code.slice_view(0, 3) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(3, 4) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(4, 7) == [u8(bytecode.OpCode.get_local), 0, 1]
		assert bf.chunk.code.slice_view(7, 8) == [u8(bytecode.OpCode.pop)]
		assert bf.chunk.code.slice_view(8, 11) == [u8(bytecode.OpCode.get_local), 0, 2]
		assert bf.chunk.code.slice_view(11, 12) == [u8(bytecode.OpCode.return_value)]

		assert bf.chunk.constants.len == 0
	}

	assert ch.constants.len == const_offset + 4

	assert ch.constants[const_offset + 0].as_fn() == bf
	assert is_value(ch.constants[const_offset + 1], 24)
	assert is_value(ch.constants[const_offset + 2], 25)
	assert is_value(ch.constants[const_offset + 3], 26)

	cpres.run()

	cpres.vm.stack_dump()
	assert is_value(cpres.vm.stack_last_popped(), 26)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_last_popped_values_of_function_calls_with_no_arguments() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	// TODO: tough to produce a correct test value: forbid empty bodied functions
	// 'fn a(){}'
	// void function call exprs leave a `nil` on the stack (like all other exprs)
	assert is_value(last_popped('no_return :: fn() {}; no_return();', a), bytecode.c_nil_value)
	assert is_value(last_popped('no_return :: fn() {}; no_return_two :: fn() { no_return(); }; no_return(); no_return_two();', a), bytecode.c_nil_value)
	// a void anonymous function returns `nil`
	assert is_value(last_popped('fn (){ a := 1 }()', a), bytecode.c_nil_value)
	assert is_value(last_popped('fn (){}()', a), bytecode.c_nil_value)

	// Referring to a function by name leaves the function itself on the stack.
	cpres := compile_program('fn a() { println("ok") }\na', a)
	defer {
		cpres.free()
	}
	cpres.run()
	last := cpres.vm.stack_last_popped()
	assert last.type == .closure
	assert last.as_closure().fun.name == 'a'
}

fn test_chunk_state_of_calling_function_directly_after_short_declaration() {
	code := 'fn a() { return 24 }()'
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

	// cpres.vm.disassemble('test_chunk_state_of_calling_function_directly_after_short_declaration ==\n== ${code}'@temp, *ch)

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
		.closure,
		.call,
		.pop,
		.return,
	]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_calling_function_directly_after_short_declaration ==\n== return 24'@temp, bf.chunk)

		assert bf.chunk.code.len == 6

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 6) == [u8(bytecode.OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert is_value(bf.chunk.constants[0], 24)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 24)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_calling_no_arg_function_after_declaration() {
	code := 'no_arg :: fn () { return 24 }; no_arg()'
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

	// cpres.vm.disassemble('test_chunk_state_of_calling_no_arg_function_after_declaration ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_calling_no_arg_function_after_declaration ==\n== return 24'@temp, bf.chunk)

		assert bf.chunk.code.len == 6

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 6) == [u8(bytecode.OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert is_value(bf.chunk.constants[0], 24)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 24)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_of_calling_anonymous_function_directly_after_short_declaration() {
	code := 'fn () { return 24 }()'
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

	// cpres.vm.disassemble('test_chunk_state_of_calling_anonymous_function_directly_after_short_declaration ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_of_calling_anonymous_function_directly_after_short_declaration ==\n== return 24'@temp, bf.chunk)

		assert bf.chunk.code.len == 6

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 6) == [u8(bytecode.OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert is_value(bf.chunk.constants[0], 24)
	}

	assert ch.constants.len == const_offset + 1
	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert is_value(cpres.vm.stack_last_popped(), 24)
	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}
