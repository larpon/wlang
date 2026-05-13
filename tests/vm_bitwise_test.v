import w.asserts
import w.bytecode { OpCode, Value }

fn test_last_popped_values_of_bitwise_expressions() {
	code_and_result := {
		// AND
		'5 & 3':     Value(1)
		'255 & 15':  Value(15)
		// OR
		'5 | 3':     Value(7)
		// XOR
		'5 ^ 3':     Value(6)
		// NOT
		'~0':        Value(-1)
		'~5':        Value(-6)
		// SHL
		'1 << 4':    Value(16)
		'1 << 10':   Value(1024)
		// SHR
		'16 >> 2':   Value(4)
		'-1 >> 1':   Value(-1)
		// USHR
		'-1 >>> 28': Value(15)
		// MOD
		'10 % 3':    Value(1)
		'-10 % 7':   Value(-3)
		'15 % 5':    Value(0)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_bitwise_and_expression() {
	mut av, acl, facts := asserts.compile_code('5 & 3')!
	assert acl.fun.chunk.code.len == 13
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.bit_and)]
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants[0] == Value(5)
	assert acl.fun.chunk.constants[1] == Value(3)

	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == Value(1)
}

fn test_chunk_state_of_bitwise_not_expression() {
	mut av, acl, facts := asserts.compile_code('~5')!
	assert acl.fun.chunk.code.len == 8
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.bit_not)]
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants[0] == Value(5)

	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == Value(-6)
}

fn test_chunk_state_of_mod_expression() {
	mut av, acl, facts := asserts.compile_code('10 % 3')!
	assert acl.fun.chunk.code.len == 13
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.mod)]
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(3)

	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == Value(1)
}
