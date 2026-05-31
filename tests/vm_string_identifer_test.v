import w.bytecode { OpCode }
import w.vm
import w.asserts

const m = &vm.Memory{}

fn test_last_popped_values_of_string_identifier_literal_expressions() {
	code_and_result_last_pop := {
		'"monkey"':                 m.w_string_value('monkey')
		'"mon" + "key"':            m.w_string_value('monkey')
		"'mon' + " + '"key"':       m.w_string_value('monkey')
		'"mon" + "key" + "banana"': m.w_string_value('monkeybanana')
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}

fn test_chunk_state_of_string_literal_expressions() {
	code := '"monkey"'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 7

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 6] == [u8(OpCode.pop)]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == av.memory().w_string_value('monkey')
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.memory().w_string_value('monkey')
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_concat_via_addition_string_literal_expressions() {
	code := '"mon" + "key"'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 13

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0010
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.add)]
	// 0011
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == av.memory().w_string_value('mon')
	assert acl.fun.chunk.constants[const_offset + 1] == av.memory().w_string_value('key')
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.memory().w_string_value('monkey')
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
