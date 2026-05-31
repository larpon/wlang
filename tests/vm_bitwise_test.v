import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_bitwise_expressions() {
	code_and_result := {
		// AND
		'5 & 3':     m.make_value(1)
		'255 & 15':  m.make_value(15)
		// OR
		'5 | 3':     m.make_value(7)
		// XOR
		'5 ^ 3':     m.make_value(6)
		// NOT
		'~0':        m.make_value(-1)
		'~5':        m.make_value(-6)
		// SHL
		'1 << 4':    m.make_value(16)
		'1 << 10':   m.make_value(1024)
		// SHR
		'16 >> 2':   m.make_value(4)
		'-1 >> 1':   m.make_value(-1)
		// USHR
		'-1 >>> 28': m.make_value(15)
		// MOD
		'10 % 3':    m.make_value(1)
		'-10 % 7':   m.make_value(-3)
		'15 % 5':    m.make_value(0)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_bitwise_and_expression() {
	mut av, acl, facts := asserts.compile_code('5 & 3')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.bit_and)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(5)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(3)

	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == m.make_value(1)
}

fn test_chunk_state_of_bitwise_not_expression() {
	mut av, acl, facts := asserts.compile_code('~5')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 8
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 6] == [u8(OpCode.bit_not)]
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(5)

	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == m.make_value(-6)
}

fn test_chunk_state_of_mod_expression() {
	mut av, acl, facts := asserts.compile_code('10 % 3')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.mod)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(10)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(3)

	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == m.make_value(1)
}
