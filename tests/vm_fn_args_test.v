import w.asserts
import w.bytecode as bc { Fn, OpCode, Value }

fn test_last_popped_values_of_functions_with_various_arguments() {
	code_and_result := {
		'one_arg :: fn(a int) { return a }; one_arg(24)':     Value(24)
		'one_arg :: fn(a int) { return a + 1 }; one_arg(24)': Value(25)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_one_arg_no_body() {
	code := 'one_arg :: fn(a int) {}; one_arg(24)'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 19

	// 0000
	assert acl.fun.chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 0]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.get_global), 0]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.call), 1]
	// 0017
	assert acl.fun.chunk.code[17..18] == [u8(OpCode.pop)]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
	{
		// av.disassemble('${@FN} ==\n== <empty body>', bf.chunk)

		assert bf.chunk.code.len == 1

		// 0000
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 2

	assert acl.fun.chunk.constants[0] as Fn == bf
	assert acl.fun.chunk.constants[1] == Value(24)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(bc.c_nil) // void function call exprs leaves a nil on the stack (like all other exprs)
	assert av.stack_ip == 1

	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_multiple_args_no_body() {
	code := 'many_arg :: fn(a int, b int, c int) {}; many_arg(24, 25, 26)'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 29

	// 0000
	assert acl.fun.chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 0]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.get_global), 0]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0015
	assert acl.fun.chunk.code[15..20] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0020
	assert acl.fun.chunk.code[20..25] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0025
	assert acl.fun.chunk.code[25..27] == [u8(OpCode.call), 3]
	// 0027
	assert acl.fun.chunk.code[27..28] == [u8(OpCode.pop)]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
	{
		// av.disassemble('${@FN} ==\n== <empty body>', bf.chunk)

		assert bf.chunk.code.len == 1

		// 0000
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 4

	assert acl.fun.chunk.constants[0] as Fn == bf
	assert acl.fun.chunk.constants[1] == Value(24)
	assert acl.fun.chunk.constants[2] == Value(25)
	assert acl.fun.chunk.constants[3] == Value(26)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(bc.c_nil) // void function call exprs leaves a nil on the stack (like all other exprs)
	assert av.stack_ip == 1

	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_one_arg_with_body() {
	code := 'one_arg :: fn(a int) { return a }; one_arg(24)'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 19

	// 0000
	assert acl.fun.chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 0]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.get_global), 0]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.call), 1]
	// 0017
	assert acl.fun.chunk.code[17..18] == [u8(OpCode.pop)]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
	{
		// av.disassemble('${@FN} ==\n== return a', bf.chunk)

		assert bf.chunk.code.len == 3

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == 2

	assert acl.fun.chunk.constants[0] as Fn == bf
	assert acl.fun.chunk.constants[1] == Value(24)

	asserts.call_and_run(mut av, acl, facts)!

	av.stack_dump()
	assert av.stack_last_popped() == Value(24)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_multiple_args_with_body() {
	code := 'many_arg :: fn(a int, b int, c int) int { a; b; return c }; many_arg(24, 25, 26)'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 29

	// 0000
	assert acl.fun.chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 0]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.get_global), 0]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0015
	assert acl.fun.chunk.code[15..20] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0020
	assert acl.fun.chunk.code[20..25] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0025
	assert acl.fun.chunk.code[25..27] == [u8(OpCode.call), 3]
	// 0027
	assert acl.fun.chunk.code[27..28] == [u8(OpCode.pop)]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as Fn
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

	assert acl.fun.chunk.constants.len == 4

	assert acl.fun.chunk.constants[0] as Fn == bf
	assert acl.fun.chunk.constants[1] == Value(24)
	assert acl.fun.chunk.constants[2] == Value(25)
	assert acl.fun.chunk.constants[3] == Value(26)

	asserts.call_and_run(mut av, acl, facts)!

	av.stack_dump()
	assert av.stack_last_popped() == Value(26)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
