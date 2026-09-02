import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_for_loop_statements() {
	code_and_result_last_pop := {
		'for j := 10; j > 0; j-- {}': m.make_value(false)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}

fn test_chunk_state_of_classic_for_loop() {
	code := 'for i := 0; i < 10; i++ { assert i < 10 }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 52

	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	assert acl.fun.chunk.code[offset + 8..offset + 11] == [u8(OpCode.get_global), 0, base]
	assert acl.fun.chunk.code[offset + 11..offset + 16] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 16..offset + 17] == [u8(OpCode.lt)]
	assert acl.fun.chunk.code[offset + 17..offset + 18] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	assert acl.fun.chunk.code[offset + 22..offset + 23] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 23..offset + 26] == [u8(OpCode.get_global), 0, base]
	assert acl.fun.chunk.code[offset + 26..offset + 31] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	assert acl.fun.chunk.code[offset + 31..offset + 32] == [u8(OpCode.lt)]
	assert acl.fun.chunk.code[offset + 32..offset + 33] == [u8(OpCode.assert)]
	assert acl.fun.chunk.code[offset + 33..offset + 36] == [u8(OpCode.get_global), 0, base]
	assert acl.fun.chunk.code[offset + 36..offset + 41] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	assert acl.fun.chunk.code[offset + 41..offset + 42] == [u8(OpCode.add)]
	assert acl.fun.chunk.code[offset + 42..offset + 45] == [u8(OpCode.set_global), 0, base]
	assert acl.fun.chunk.code[offset + 45..offset + 46] == [u8(OpCode.loop)] //, X, X, X, X]
	assert acl.fun.chunk.code[offset + 50..offset + 51] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 51..offset + 52] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 4
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(0)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(10)
	assert acl.fun.chunk.constants[const_offset + 2] == m.make_value(10)
	assert acl.fun.chunk.constants[const_offset + 3] == m.make_value(1)
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(false)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
