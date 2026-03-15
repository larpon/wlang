import w.bytecode { Fn, OpCode, Value }
import w.asserts

fn test_chunk_state_of_context_in_fn() {
	code := 'fn foo() int { return context.user_index }; context.user_index = 7; foo()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	offset := asserts.context_init_offset(acl.fun.chunk)
	assert offset > 0, 'context init should be present'

	assert acl.fun.chunk.code[offset] == u8(OpCode.closure)
	assert acl.fun.chunk.code[offset + 3] == u8(OpCode.set_global)

	assert acl.fun.chunk.code[offset + 5] == u8(OpCode.get_context)
	assert acl.fun.chunk.code[offset + 6] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 8] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 10] == u8(OpCode.member_set)
	assert acl.fun.chunk.code[offset + 11] == u8(OpCode.nil)
	assert acl.fun.chunk.code[offset + 12] == u8(OpCode.pop)

	assert acl.fun.chunk.code[offset + 13] == u8(OpCode.get_global)
	assert acl.fun.chunk.code[offset + 15] == u8(OpCode.call)
	assert acl.fun.chunk.code[offset + 16] == 0 // arg_count = 0
	assert acl.fun.chunk.code[offset + 17] == u8(OpCode.pop)
	assert acl.fun.chunk.code[offset + 18] == u8(OpCode.return)

	bf := acl.fun.chunk.constants[4] as Fn
	{
		// av.disassemble('${@FN} ==\n== return context.user_index', bf.chunk)

		assert bf.chunk.code[0] == u8(OpCode.get_context)
		assert bf.chunk.code[1] == u8(OpCode.constant)
		assert bf.chunk.code[3] == u8(OpCode.member_get)
		assert bf.chunk.code[4] == u8(OpCode.return_value)
	}

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(7)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
