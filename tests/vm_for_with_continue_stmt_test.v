import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_for_loop_with_continue() {
	code := 'for { continue }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 19

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.loop)] //, X, X, X, X]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 18] == [u8(OpCode.pop)]
	// 0018
	assert acl.fun.chunk.code[offset + 18..offset + 19] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0

	// Infinite loop, so we do not run the code
	// asserts.call_and_run(mut av, acl, facts)!
	//
	// assert av.stack_last_popped() == m.make_value(true) // the de-sugared `true` in `for true {`
	// assert av.stack_pop() == av.make_value(acl)
	// assert av.stack_ip == 0
}
