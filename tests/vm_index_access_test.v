import w.bytecode { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_various_index_access_expressions() {
	code_and_result := {
		'[1, 2, 3][0]':                                  Value(1)
		'[1 + 2, 3 * 4, 5 + 6][2]':                      Value(11)
		'[1, 2, 3][1]':                                  Value(2)
		'[1, 2, 3][0 + 2]':                              Value(3)
		'[[1, 1, 1]][0][0]':                             Value(1)
		// TODO: should be checked as errors
		// '[][0]':                                         Value(Null)
		// '[1, 2, 3][99]':                                 Value(Null)
		// '[1][-1]':                                       Value(Null)
		'#{1: 1, 2: 2}[1]':                              Value(1)
		'#{1: 1, 2: 2}[2]':                              Value(2)
		// TODO: should be checked as errors
		// '#{1: 1}[0]':                                    Value(Null)
		// '#{}[0]':                                        Value(Null)
		'#{"one": 1, "two": 2, "three": 3}["o" + "ne"]': Value(1)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_index_expression_on_array_init() {
	code := '[1, 2, 3][1 + 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 16

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.array), 3]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.constant), 3]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.constant), 4]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.add)]
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.index)]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.pop)]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 5
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)
	assert acl.fun.chunk.constants[2] == Value(3)
	assert acl.fun.chunk.constants[3] == Value(1)
	assert acl.fun.chunk.constants[4] == Value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(3)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_index_expression_on_map_init() {
	code := '#{1: 2}[2 - 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 14

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.map), 1]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.constant), 2]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.constant), 3]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.subtract)]
	// 0011
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.index)]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)
	assert acl.fun.chunk.constants[2] == Value(2)
	assert acl.fun.chunk.constants[3] == Value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(2)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
