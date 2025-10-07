import w.vm { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_functions_with_various_arguments() {
	code_and_result := {
		'one_arg :: fn(a int) { return a }; one_arg(24)':     Value(24)
		'one_arg :: fn(a int) { return a + 1 }; one_arg(24)': Value(25)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_one_arg_no_body() {
	code := 'one_arg :: fn(a int) {}; one_arg(24)'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 13

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.get_global), 1]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 2]
	// 0009
	assert acl.fun.chunk.code[9..11] == [u8(OpCode.call), 1]
	// 0011
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== <empty body>', bf.chunk)

		assert bf.chunk.code.len == 1

		// 0000
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 3

	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('one_arg')
	assert acl.fun.chunk.constants[2] == Value(24)

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_pop() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_multiple_args_no_body() {
	code := 'many_arg :: fn(a int, b int, c int) {}; many_arg(24, 25, 26)'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 17

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.get_global), 1]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 2]
	// 0009
	assert acl.fun.chunk.code[9..11] == [u8(OpCode.constant), 3]
	// 0011
	assert acl.fun.chunk.code[11..13] == [u8(OpCode.constant), 4]
	// 0013
	assert acl.fun.chunk.code[13..15] == [u8(OpCode.call), 3]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.pop)]
	// 0016
	assert acl.fun.chunk.code[16..17] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== <empty body>', bf.chunk)

		assert bf.chunk.code.len == 1

		// 0000
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 5

	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('many_arg')
	assert acl.fun.chunk.constants[2] == Value(24)
	assert acl.fun.chunk.constants[3] == Value(25)
	assert acl.fun.chunk.constants[4] == Value(26)

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(26)
	assert av.stack_pop() == Value(25)
	assert av.stack_pop() == Value(24)
	assert av.stack_pop() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_one_arg_with_body() {
	code := 'one_arg :: fn(a int) { return a }; one_arg(24)'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 13

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.get_global), 1]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 2]
	// 0009
	assert acl.fun.chunk.code[9..11] == [u8(OpCode.call), 1]
	// 0011
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== return a', bf.chunk)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 3

	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('one_arg')
	assert acl.fun.chunk.constants[2] == Value(24)

	asserts.call_and_run(mut av, acl, acf)!

	av.stack_dump()
	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_multiple_args_with_body() {
	code := 'many_arg :: fn(a int, b int, c int) int { a; b; return c }; many_arg(24, 25, 26)'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 17

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.get_global), 1]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 2]
	// 0009
	assert acl.fun.chunk.code[9..11] == [u8(OpCode.constant), 3]
	// 0011
	assert acl.fun.chunk.code[11..13] == [u8(OpCode.constant), 4]
	// 0013
	assert acl.fun.chunk.code[13..15] == [u8(OpCode.call), 3]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.pop)]
	// 0016
	assert acl.fun.chunk.code[16..17] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== return a', bf.chunk)

		assert bf.chunk.code.len == 9

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.pop)]
		// 0003
		assert bf.chunk.code[3..5] == [u8(OpCode.get_local), 1]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert bf.chunk.code[6..8] == [u8(OpCode.get_local), 2]
		// 0008
		assert bf.chunk.code[8..9] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 5

	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('many_arg')
	assert acl.fun.chunk.constants[2] == Value(24)
	assert acl.fun.chunk.constants[3] == Value(25)
	assert acl.fun.chunk.constants[4] == Value(26)

	asserts.call_and_run(mut av, acl, acf)!

	av.stack_dump()
	assert av.stack_last_popped() == Value(26)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
