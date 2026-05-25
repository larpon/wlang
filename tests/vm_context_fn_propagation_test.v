import w.bytecode { Fn, OpCode, Value }
import w.asserts

fn test_chunk_state_of_context_in_fn() {
	code := 'fn foo() int { return context.user_index }; context.user_index = 7; foo()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	offset := asserts.context_init_offset(acl.fun.chunk)
	assert offset > 0, 'context init should be present'

	assert acl.fun.chunk.code[offset] == u8(OpCode.closure)
	assert acl.fun.chunk.code[offset + 6] == u8(OpCode.set_global)

	assert acl.fun.chunk.code[offset + 8] == u8(OpCode.get_context)
	assert acl.fun.chunk.code[offset + 9] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 14] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 19] == u8(OpCode.member_set)

	assert acl.fun.chunk.code[offset + 20] == u8(OpCode.get_global)
	assert acl.fun.chunk.code[offset + 22] == u8(OpCode.call)
	assert acl.fun.chunk.code[offset + 23] == 0 // arg_count = 0
	assert acl.fun.chunk.code[offset + 24] == u8(OpCode.pop)
	assert acl.fun.chunk.code[offset + 25] == u8(OpCode.return)

	// NOTE: `foo`'s index in the constants pool depends on `struct context`'s field count
	// and on other Fn constants (e.g. `mem.default_allocator`) that the context init pulls in.
	mut bf := Fn{}
	for c in acl.fun.chunk.constants {
		if c is Fn && c.name == 'foo' {
			bf = c
			break
		}
	}
	assert bf.name == 'foo'
	{
		// av.disassemble('${@FN} ==\n== return context.user_index', bf.chunk)

		assert bf.chunk.code[0] == u8(OpCode.get_context)
		assert bf.chunk.code[1] == u8(OpCode.constant)
		assert bf.chunk.code[6] == u8(OpCode.member_get)
		assert bf.chunk.code[7] == u8(OpCode.return_value)
	}

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(7)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
