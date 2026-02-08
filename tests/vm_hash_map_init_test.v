import w.bytecode { Map, OpCode, Value }
import w.asserts

fn test_last_popped_values_of_map_init_expressions() {
	code_and_result := {
		// TODO: '{}': Should error
		// TODO: '#{}': Should error
		'#{1: 2, 3: 4, 5: 6}':           Value(Map.create(Value(1), Value(2), Value(3),
			Value(4), Value(5), Value(6)))
		'#{1: 2 + 3, 4: 5 * 6}':         Value(Map.create(Value(1), Value(5), Value(4),
			Value(30)))
		'#[string]string{}':             Value(Map{})
		'#{1: 2, 2: 3}':                 Value(Map.create(Value(1), Value(2), Value(2),
			Value(3)))
		'#{1 + 1: 2 * 2, 3 + 3: 4 * 4}': Value(Map.create(Value(2), Value(4), Value(6),
			Value(16)))
		// TODO: correctly gives an error, but it is not checked anywhere ... '{1 + 1: 2 * 2, 3 + 3: 4 * 4}': Value(Map.create(Value(2), Value(4), Value(6), Value(16)))
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_empty_map() {
	code := '#[int]int{}'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 4

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.map), 0]
	// 0002
	assert acl.fun.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert acl.fun.chunk.code[3..4] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(Map{})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_map_init_expression() {
	code := '#{1: 2, 3: 4, 5: 6}'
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
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.constant), 3]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.constant), 4]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.constant), 5]
	// 0012
	assert acl.fun.chunk.code[12..14] == [u8(OpCode.map), 3]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.pop)]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 6
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)
	assert acl.fun.chunk.constants[2] == Value(3)
	assert acl.fun.chunk.constants[3] == Value(4)
	assert acl.fun.chunk.constants[4] == Value(5)
	assert acl.fun.chunk.constants[5] == Value(6)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(Map.create(Value(1), Value(2), Value(3), Value(4),
		Value(5), Value(6)))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
