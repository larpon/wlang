import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

// fn test_last_popped_values_of_logical_expressions() {
// 	code_and_result_last_pop := {
// 		'true && true':   m.make_value(true)
// 	}
// 	asserts.expect_last_popped_value(code_and_result_last_pop)!
// }

fn test_chunk_state_of_for_while_style_loop() {
	code := 'i := 0; for i < 10 { assert i < 10; i++ }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 47

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 7] == [u8(OpCode.set_global), asserts.c_user_globals_base]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 9] == [u8(OpCode.get_global), asserts.c_user_globals_base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 14] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 15] == [u8(OpCode.lt)]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.pop)]
	// 0021
	assert acl.fun.chunk.code[offset + 21..offset + 23] == [u8(OpCode.get_global),
		asserts.c_user_globals_base]
	// 0023
	assert acl.fun.chunk.code[offset + 23..offset + 28] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0028
	assert acl.fun.chunk.code[offset + 28..offset + 29] == [u8(OpCode.lt)]
	// 0029
	assert acl.fun.chunk.code[offset + 29..offset + 30] == [u8(OpCode.assert)]
	// 0030
	assert acl.fun.chunk.code[offset + 30..offset + 32] == [u8(OpCode.get_global),
		asserts.c_user_globals_base]
	// 0032
	assert acl.fun.chunk.code[offset + 32..offset + 37] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0037
	assert acl.fun.chunk.code[offset + 37..offset + 38] == [u8(OpCode.add)]
	// 0038
	assert acl.fun.chunk.code[offset + 38..offset + 40] == [u8(OpCode.set_global),
		asserts.c_user_globals_base]
	// 0040
	assert acl.fun.chunk.code[offset + 40..offset + 41] == [u8(OpCode.loop)] //, X, X, X, X]
	// 0045
	assert acl.fun.chunk.code[offset + 45..offset + 46] == [u8(OpCode.pop)]
	// 0046
	assert acl.fun.chunk.code[offset + 46..offset + 47] == [u8(OpCode.return)]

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
