import w
import w.bytecode as bc { OpCode }
import w.vm
import w.asserts

const m = &vm.Memory{}

const program_01 = 'no_return :: fn() {}; no_return();'
const program_02 = 'no_return :: fn() {}; no_return_two :: fn() { no_return(); }; no_return(); no_return_two();'
const program_03 = 'fn (){ a := 1 }()'
const program_04 = 'fn (){}()'
// const program_05 = 'fn a(){}'

fn test_last_popped_values_of_function_calls_with_no_arguments() {
	// test_value_case_2_fn := asserts.compile_code_to_vm_closure('', 'no_return')!

	mut test_value_case_5_fn := asserts.compile_code_to_vm_closure('println("ok")', 'a')!

	// test_value_case_0_fn := asserts.compile_code_to_vm_closure(program_05, 'main')!
	code_and_result := {
		'five_plus_ten :: fn() int { return 5 + 10 }; five_plus_ten()':                                                                    m.make_value(15)
		'one :: fn() int { return 1 }; two :: fn() int { return 2 }; one() + two()':                                                       m.make_value(3)
		'a :: fn() int { return 1 }; b :: fn() int { return a() + 1 }; c :: fn() int { return b() + 1 }; c();':                            m.make_value(3)
		'one :: fn() int { return 5 }; two :: fn() int { return one() }; three :: fn() int { return two() }; three()':                     m.make_value(5)
		'fn one() int { return 5 }; fn two() int { return one() }; fn three() int { return two() }; three()':                              m.make_value(5)
		// TODO: tough to produce a correct test value: forbid empty bodied functions
		// program_05:                                                                                                                       av.make_value(test_value_case_0_fn)
		'returns_one :: fn() int { return 1 }; returns_one_returner :: fn() fn() int { return returns_one }; returns_one_returner()();':   m.make_value(1)
		'returns_one :: fn() int { return 1; }; returns_one_returner :: fn() fn() int { return returns_one; }; returns_one_returner()();': m.make_value(1)
		program_01:                                                                                                                        m.make_value(bc.c_nil) // void function call exprs leaves a nil on the stack (like all other exprs)
		program_02:                                                                                                                        m.make_value(bc.c_nil)
		program_03:                                                                                                                        m.make_value(bc.c_nil) // void anonymous function returns nil
		program_04:                                                                                                                        m.make_value(bc.c_nil) // void anonymous function returns nil
		'fn a() { println("ok") }\na':                                                                                                     m.make_value(test_value_case_5_fn)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_calling_function_directly_after_short_declaration() {
	code := 'fn a() { return 24 }()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.call)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)

		assert bf.chunk.code.len == 6

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == m.make_value(24)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(24)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_calling_no_arg_function_after_declaration() {
	code := 'no_arg :: fn () { return 24 }; no_arg()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, base]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 14] == [u8(OpCode.call), 0]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 15] == [u8(OpCode.pop)]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)

		assert bf.chunk.code.len == 6

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == m.make_value(24)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(24)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_calling_anonymous_function_directly_after_short_declaration() {
	code := 'fn () { return 24 }()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.call)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)

		assert bf.chunk.code.len == 6

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == m.make_value(24)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(24)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
