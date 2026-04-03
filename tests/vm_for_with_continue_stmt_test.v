import w.bytecode { OpCode }
import w.asserts

fn test_chunk_state_of_for_loop_with_continue() {
	code := 'for { continue }'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 19

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.loop)] //, X, X, X, X]
	// 0017
	assert acl.fun.chunk.code[17..18] == [u8(OpCode.pop)]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0

	// Infinite loop, so we do not run the code
	// asserts.call_and_run(mut av, acl, facts)!
	//
	// assert av.stack_last_popped() == Value(true) // the de-sugared `true` in `for true {`
	// assert av.stack_pop() == Value(acl)
	// assert av.stack_ip == 0
}
