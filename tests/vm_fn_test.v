import w.bytecode { Closure, OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_function_declarations() {
	// TODO: tough to produce a correct test value: forbid empty bodied functions
	// test_value_case_0_fn := asserts.compile_code_to_vm_closure('', 'a')!
	// code_and_result := {
	// 	'fn a(){}': av.make_value(test_value_case_0_fn)
	// }
	// asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_short_decl_function_with_body_with_return() {
	// `b := a` references `a` so dead-code removal keeps it; it appends a
	// get_global+set_global pair after the inspected closure/set_global.
	code := 'fn a() int { return 5 + 10 }\nb := a'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	glob_slot_lo := acl.fun.chunk.code[offset + 8]
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := acl.fun.chunk.code[offset + 11]
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, ref_slot_lo]
	// 0012
	b_slot_lo := acl.fun.chunk.code[offset + 14]
	assert acl.fun.chunk.code[offset + 12..offset + 15] == [u8(OpCode.set_global), 0, b_slot_lo]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== return 5 + 10', bf.chunk)

		assert bf.chunk.code.len == 12

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
		// 0010
		assert bf.chunk.code[10..11] == [u8(OpCode.add)]
		// 0011
		assert bf.chunk.code[11..12] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == m.make_value(5)
		assert bf.chunk.constants[1] == m.make_value(10)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_body() {
	// `b := a` references `a` so dead-code removal keeps it; it appends a
	// get_global+set_global pair after the inspected closure/set_global.
	code := 'fn a() { 5 + 10 }\nb := a'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	glob_slot_lo := acl.fun.chunk.code[offset + 8]
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := acl.fun.chunk.code[offset + 11]
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, ref_slot_lo]
	// 0012
	b_slot_lo := acl.fun.chunk.code[offset + 14]
	assert acl.fun.chunk.code[offset + 12..offset + 15] == [u8(OpCode.set_global), 0, b_slot_lo]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== 5 + 10', bf.chunk)

		assert bf.chunk.code.len == 13

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
		// 0010
		assert bf.chunk.code[10..11] == [u8(OpCode.add)]
		// 0011
		assert bf.chunk.code[11..12] == [u8(OpCode.pop)]
		// 0012
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == m.make_value(5)
		assert bf.chunk.constants[1] == m.make_value(10)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_multi_stmt_body() {
	// `b := a` references `a` so dead-code removal keeps it; it appends a
	// get_global+set_global pair after the inspected closure/set_global.
	code := 'fn a() { 1; 2 }\nb := a'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	glob_slot_lo := acl.fun.chunk.code[offset + 8]
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := acl.fun.chunk.code[offset + 11]
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, ref_slot_lo]
	// 0012
	b_slot_lo := acl.fun.chunk.code[offset + 14]
	assert acl.fun.chunk.code[offset + 12..offset + 15] == [u8(OpCode.set_global), 0, b_slot_lo]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== 1; 2', bf.chunk)

		assert bf.chunk.code.len == 13

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert bf.chunk.code[6..11] == [u8(OpCode.constant), 0, 0, 0, 1]
		// 0011
		assert bf.chunk.code[11..12] == [u8(OpCode.pop)]
		// 0012
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == m.make_value(1)
		assert bf.chunk.constants[1] == m.make_value(2)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_empty_body() {
	// `b := a` references `a` so dead-code removal keeps it; it appends a
	// get_global+set_global pair after the inspected closure/set_global.
	code := 'fn a() {}\nb := a'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	glob_slot_lo := acl.fun.chunk.code[offset + 8]
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, glob_slot_lo]
	// 0009 (b := a): read `a`, then store into `b`
	ref_slot_lo := acl.fun.chunk.code[offset + 11]
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, ref_slot_lo]
	// 0012
	b_slot_lo := acl.fun.chunk.code[offset + 14]
	assert acl.fun.chunk.code[offset + 12..offset + 15] == [u8(OpCode.set_global), 0, b_slot_lo]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== <empty func>', bf.chunk)

		assert bf.chunk.code.len == 1
		// 0001
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
