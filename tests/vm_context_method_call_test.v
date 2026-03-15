import w.bytecode { OpCode, Value }
import w.asserts

fn test_chunk_state_of_context_method_call() {
	code := 'context.user_index = 5; context.test_method()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	offset := asserts.context_init_offset(acl.fun.chunk)
	assert offset > 0, 'context init should be present'

	assert acl.fun.chunk.code[offset] == u8(OpCode.get_context)
	assert acl.fun.chunk.code[offset + 1] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 3] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 5] == u8(OpCode.member_set)
	assert acl.fun.chunk.code[offset + 6] == u8(OpCode.nil)
	assert acl.fun.chunk.code[offset + 7] == u8(OpCode.pop)

	assert acl.fun.chunk.code[offset + 8] == u8(OpCode.get_global)
	assert acl.fun.chunk.code[offset + 10] == u8(OpCode.get_context)
	assert acl.fun.chunk.code[offset + 11] == u8(OpCode.call)
	assert acl.fun.chunk.code[offset + 12] == 1 // arg_count = 1 (receiver)

	assert acl.fun.chunk.code[offset + 13] == u8(OpCode.pop)
	assert acl.fun.chunk.code[offset + 14] == u8(OpCode.return)

	assert acl.fun.chunk.code.len == offset + 15

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(6)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
