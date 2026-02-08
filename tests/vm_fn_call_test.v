import w
import w.bytecode as bc { Fn, OpCode, Value }
import w.asserts

const program_01 = 'no_return :: fn() {}; no_return();'
const program_02 = 'no_return :: fn() {}; no_return_two :: fn() { no_return(); }; no_return(); no_return_two();'
const program_03 = 'fn (){ a := 1 }()'
const program_04 = 'fn (){}()'
// const program_05 = 'fn a(){}'

fn test_last_popped_values_of_function_calls_with_no_arguments() {
	test_value_case_1_fn := asserts.compile_code_to_vm_closure(program_01, w.c_program_fn_ident)!
	// test_value_case_2_fn := asserts.compile_code_to_vm_closure('', 'no_return')!
	test_value_case_3_fn := asserts.compile_code_to_vm_closure(program_03, w.c_program_fn_ident)!
	test_value_case_4_fn := asserts.compile_code_to_vm_closure(program_04, w.c_program_fn_ident)!

	mut test_value_case_5_fn := asserts.compile_code_to_vm_closure('println("ok")', 'a')!
	// TODO: find a way to do this without shoehorning
	test_value_case_5_fn.fun.num_locals++

	// test_value_case_0_fn := asserts.compile_code_to_vm_closure(program_05, 'main')!
	code_and_result := {
		'five_plus_ten :: fn() int { return 5 + 10 }; five_plus_ten()':                                                                    Value(15)
		'one :: fn() int { return 1 }; two :: fn() int { return 2 }; one() + two()':                                                       Value(3)
		'a :: fn() int { return 1 }; b :: fn() int { return a() + 1 }; c :: fn() int { return b() + 1 }; c();':                            Value(3)
		'one :: fn() int { return 5 }; two :: fn() int { return one() }; three :: fn() int { return two() }; three()':                     Value(5)
		'fn one() int { return 5 }; fn two() int { return one() }; fn three() int { return two() }; three()':                              Value(5)
		// TODO: tough to produce a correct test value: forbid empty bodied functions
		// program_05:                                                                                                                       Value(test_value_case_0_fn)
		'returns_one :: fn() int { return 1 }; returns_one_returner :: fn() fn() int { return returns_one }; returns_one_returner()();':   Value(1)
		'returns_one :: fn() int { return 1; }; returns_one_returner :: fn() fn() int { return returns_one; }; returns_one_returner()();': Value(1)
		program_01:                                                                                                                        Value(test_value_case_1_fn)
		program_02:                                                                                                                        Value(bc.c_nil) // TODO: maybe return VM ".unknown" in this case?
		program_03:                                                                                                                        Value(test_value_case_3_fn) // NOTE: The anonymous function does not return anything and is correctly popped off the stack in the VM's handling of `.return`
		program_04:                                                                                                                        Value(test_value_case_4_fn) // TODO: this should... uhm.. probably fail? it's useless... I think?
		'fn a() { println("ok") }':                                                                                                        Value(test_value_case_5_fn)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_calling_function_directly_after_short_declaration() {
	code := 'fn a() { return 24 }()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 7

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..4] == [u8(OpCode.call)]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.pop)]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value(24)
	}

	assert acl.fun.chunk.constants.len == 1
	assert acl.fun.chunk.constants[0] as Fn == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_calling_no_arg_function_after_declaration() {
	code := 'no_arg :: fn () { return 24 }; no_arg()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 11

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 0]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.get_global), 0]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.call)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.pop)]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value(24)
	}

	assert acl.fun.chunk.constants.len == 1
	assert acl.fun.chunk.constants[0] as Fn == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_calling_anonymous_function_directly_after_short_declaration() {
	code := 'fn () { return 24 }()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 7

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..4] == [u8(OpCode.call)]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.pop)]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
	{
		// av.disassemble('${@FN} ==\n== return 24', bf.chunk)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value(24)
	}

	assert acl.fun.chunk.constants.len == 1
	assert acl.fun.chunk.constants[0] as Fn == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
