import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_context_push() {
	code := 'push_context { context.user_index = 1 }; context.user_index'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	offset := asserts.context_init_offset(acl.fun.chunk)
	assert offset > 0, 'context init should be present'

	assert acl.fun.chunk.code[offset] == u8(OpCode.context_push)

	assert acl.fun.chunk.code[offset + 1] == u8(OpCode.get_context)
	assert acl.fun.chunk.code[offset + 2] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 7] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 12] == u8(OpCode.member_set)

	assert acl.fun.chunk.code[offset + 13] == u8(OpCode.context_pop)

	assert acl.fun.chunk.code[offset + 14] == u8(OpCode.get_context)
	assert acl.fun.chunk.code[offset + 15] == u8(OpCode.constant)
	assert acl.fun.chunk.code[offset + 20] == u8(OpCode.member_get)
	assert acl.fun.chunk.code[offset + 21] == u8(OpCode.pop)
	assert acl.fun.chunk.code[offset + 22] == u8(OpCode.return)

	assert acl.fun.chunk.code.len == offset + 23

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(0)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
