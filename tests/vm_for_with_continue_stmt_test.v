import w.bytecode { OpCode }
import w.asserts

fn test_chunk_state_of_for_loop_with_continue() {
	code := 'for { continue }'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 13

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[4..5] == [u8(OpCode.pop)]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.jump)] //, X, X]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.loop)] //, X, X]
	// 0011
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0

	// Infinite loop, so we do not run the code
	// asserts.call_and_run(mut av, acl, facts)!
	//
	// assert av.stack_last_popped() == Value(true) // the de-sugared `true` in `for true {`
	// assert av.stack_pop() == Value(acl)
	// assert av.stack_ip == 0
}
