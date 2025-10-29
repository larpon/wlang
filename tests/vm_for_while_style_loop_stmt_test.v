import w.vm { OpCode, Value }
import w.asserts

// fn test_last_popped_values_of_logical_expressions() {
// 	code_and_result_last_pop := {
// 		'true && true':   Value(true)
// 	}
// 	asserts.expect_last_popped_value(code_and_result_last_pop)!
// }

fn test_chunk_state_of_for_while_style_loop() {
	code := 'i := 0; for i < 10 { assert i < 10; i++ }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 34

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.set_global), 0]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.get_global), 0]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.constant), 1]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.lt)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[13..15] == [u8(OpCode.get_global), 0]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.constant), 2]
	// 0017
	assert acl.fun.chunk.code[17..18] == [u8(OpCode.lt)]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.assert)]
	// 0019
	assert acl.fun.chunk.code[19..21] == [u8(OpCode.get_global), 0]
	// 0021
	assert acl.fun.chunk.code[21..23] == [u8(OpCode.get_global), 0]
	// 0023
	assert acl.fun.chunk.code[23..25] == [u8(OpCode.constant), 3]
	// 0025
	assert acl.fun.chunk.code[25..26] == [u8(OpCode.add)]
	// 0026
	assert acl.fun.chunk.code[26..28] == [u8(OpCode.set_global), 0]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.pop)]
	// 0029
	assert acl.fun.chunk.code[29..30] == [u8(OpCode.loop)] //, X, X]
	// 0032
	assert acl.fun.chunk.code[32..33] == [u8(OpCode.pop)]
	// 0033
	assert acl.fun.chunk.code[33..34] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(0)
	assert acl.fun.chunk.constants[1] == Value(10)
	assert acl.fun.chunk.constants[2] == Value(10)
	assert acl.fun.chunk.constants[3] == Value(1)
	asserts.call_and_run(mut av, acl, acf)!

	// av.stack_dump()

	assert av.stack_last_popped() == Value(false)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
