import w.vm { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_string_identifier_literal_expressions() {
	code_and_result_last_pop := {
		'"monkey"':                 Value('monkey')
		'"mon" + "key"':            'monkey'
		"'mon' + " + '"key"':       'monkey'
		'"mon" + "key" + "banana"': 'monkeybanana'
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}

fn test_chunk_state_of_string_literal_expressions() ! {
	code := '"monkey"'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 4

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] == Value('monkey')
	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() == Value('monkey')
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_concat_via_addition_string_literal_expressions() ! {
	code := '"mon" + "key"'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 7

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.add)]
	// 0005
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value('mon')
	assert af.chunk.constants[1] == Value('key')
	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() == Value('monkey')
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
