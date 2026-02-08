import w.asserts
import w.bytecode { OpCode, Value }

fn test_last_popped_values_of_array_init_expressions() {
	code_and_result := {
		'[]int{}':               Value([]Value{})
		'[1, 2, 3]':             Value([Value(1), 2, 3])
		'[1 + 2, 3 * 4, 5 + 6]': Value([Value(3), 12, 11])
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_empty_array_init_expression() {
	code := '[]int{}'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 4

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.array), 0]
	// 0002
	assert acl.fun.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert acl.fun.chunk.code[3..4] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value([]Value{})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_array_init_expression() {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.array), 3]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)
	assert acl.fun.chunk.constants[2] == Value(3)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value([Value(1), 2, 3])
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_expressions_in_array_init_expression() {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 19

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..5] == [u8(OpCode.add)]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.constant), 2]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 3]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.subtract)]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.constant), 4]
	// 0012
	assert acl.fun.chunk.code[12..14] == [u8(OpCode.constant), 5]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.multiply)]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.array), 3]
	// 0017
	assert acl.fun.chunk.code[17..18] == [u8(OpCode.pop)]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 6
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)
	assert acl.fun.chunk.constants[2] == Value(3)
	assert acl.fun.chunk.constants[3] == Value(4)
	assert acl.fun.chunk.constants[4] == Value(5)
	assert acl.fun.chunk.constants[5] == Value(6)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value([Value(3), -1, 30])
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
