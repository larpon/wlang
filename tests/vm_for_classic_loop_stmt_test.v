import w.vm { OpCode, Value }
import w.asserts

// fn test_last_popped_values_of_logical_expressions() {
// 	code_and_result_last_pop := {
// 		'true && true':   Value(true)
// 	}
// 	asserts.expect_last_popped_value(code_and_result_last_pop)!
// }

fn test_chunk_state_of_classic_for_loop() {
	code := 'for i := 0; i < 10; i++ { println(i); assert i < 10 }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 37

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
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.print)]
	// 0016
	assert acl.fun.chunk.code[16..18] == [u8(OpCode.get_global), 0]
	// 0018
	assert acl.fun.chunk.code[18..20] == [u8(OpCode.constant), 2]
	// 0020
	assert acl.fun.chunk.code[20..21] == [u8(OpCode.lt)]
	// 0021
	assert acl.fun.chunk.code[21..22] == [u8(OpCode.assert)]
	// 0022
	assert acl.fun.chunk.code[22..24] == [u8(OpCode.get_global), 0]
	// 0024
	assert acl.fun.chunk.code[24..26] == [u8(OpCode.get_global), 0]
	// 0026
	assert acl.fun.chunk.code[26..28] == [u8(OpCode.constant), 3]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.add)]
	// 0029
	assert acl.fun.chunk.code[29..31] == [u8(OpCode.set_global), 0]
	// 0031
	assert acl.fun.chunk.code[31..32] == [u8(OpCode.pop)]
	// 0032
	assert acl.fun.chunk.code[32..33] == [u8(OpCode.loop)] //, X, X]
	// 0035
	assert acl.fun.chunk.code[35..36] == [u8(OpCode.pop)]
	// 0036
	assert acl.fun.chunk.code[36..37] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(0)
	assert acl.fun.chunk.constants[1] == Value(10)
	assert acl.fun.chunk.constants[2] == Value(10)
	assert acl.fun.chunk.constants[3] == Value(1)
	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
