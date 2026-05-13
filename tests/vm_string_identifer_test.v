import w.bytecode { OpCode, Value, w_string_value }
import w.asserts

fn test_last_popped_values_of_string_identifier_literal_expressions() {
	code_and_result_last_pop := {
		'"monkey"':                 w_string_value('monkey')
		'"mon" + "key"':            w_string_value('monkey')
		"'mon' + " + '"key"':       w_string_value('monkey')
		'"mon" + "key" + "banana"': w_string_value('monkeybanana')
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}

fn test_chunk_state_of_string_literal_expressions() {
	code := '"monkey"'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 7

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.pop)]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 1
	assert acl.fun.chunk.constants[0] == w_string_value('monkey')
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == w_string_value('monkey')
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_concat_via_addition_string_literal_expressions() {
	code := '"mon" + "key"'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 13

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.add)]
	// 0011
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == w_string_value('mon')
	assert acl.fun.chunk.constants[1] == w_string_value('key')
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == w_string_value('monkey')
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
