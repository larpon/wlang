import w.bytecode { OpCode, Value }
import w.asserts

// fn test_last_popped_values_of_logical_expressions() {
// 	code_and_result_last_pop := {
// 		'true && true':   Value(true)
// 	}
// 	asserts.expect_last_popped_value(code_and_result_last_pop)!
// }

fn test_chunk_state_of_for_while_style_loop() {
	code := 'i := 0; for i < 10 { assert i < 10; i++ }'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 47

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.set_global), 0]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.get_global), 0]
	// 0009
	assert acl.fun.chunk.code[9..14] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.lt)]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0020
	assert acl.fun.chunk.code[20..21] == [u8(OpCode.pop)]
	// 0021
	assert acl.fun.chunk.code[21..23] == [u8(OpCode.get_global), 0]
	// 0023
	assert acl.fun.chunk.code[23..28] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.lt)]
	// 0029
	assert acl.fun.chunk.code[29..30] == [u8(OpCode.assert)]
	// 0030
	assert acl.fun.chunk.code[30..32] == [u8(OpCode.get_global), 0]
	// 0032
	assert acl.fun.chunk.code[32..37] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0037
	assert acl.fun.chunk.code[37..38] == [u8(OpCode.add)]
	// 0038
	assert acl.fun.chunk.code[38..40] == [u8(OpCode.set_global), 0]
	// 0040
	assert acl.fun.chunk.code[40..41] == [u8(OpCode.loop)] //, X, X, X, X]
	// 0045
	assert acl.fun.chunk.code[45..46] == [u8(OpCode.pop)]
	// 0046
	assert acl.fun.chunk.code[46..47] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(0)
	assert acl.fun.chunk.constants[1] == Value(10)
	assert acl.fun.chunk.constants[2] == Value(10)
	assert acl.fun.chunk.constants[3] == Value(1)
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
