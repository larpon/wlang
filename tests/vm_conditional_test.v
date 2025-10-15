import w.vm { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_if_else_stmts() {
	code_and_result := {
		'if true { 10 }':                Value(10)
		'if true { 10 } else { 20 }':    Value(10)
		'if false { 10 } else { 20 }':   Value(20)
		// 'if 1 { 10 }':                               Value(10) // TODO: type mismatch error
		'if 1 < 2 { 10 }':               Value(10)
		'if 1 < 2 { 10 } else { 20 }':   Value(10)
		'if 1 > 2 { 10 } else { 20 }':   Value(20)
		'if (1 < 2) { 10 }':             Value(10)
		'if (1 < 2) { 10 } else { 20 }': Value(10)
		'if (1 > 2) { 10 } else { 20 }': Value(20)
		// TODO: figure out what these should result in. relative jumps gives nil, direct gives the last stack value for some reason... *sigh*
		// 'if 1 > 2 { 10 }':                      vm.c_nil
		// 'if false { 10 }':                      vm.c_nil
		// 'if false { 10 } else if false { 20 }': vm.c_nil
		// 'if ((if false { 10 })) { 10 } else { 20 }': Value(20) // TODO: odd case, the inner if leaves a nil on the stack and would thus be a runtime error, force an `else` in such cases
	}
	asserts.expect_popped_value(code_and_result)!
}

fn test_chunk_state_for_if_tail_expr() {
	mut av, acl, acf := asserts.compile_code('if true { 10 } 3333')!

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 14
	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 2..6] == [u8(OpCode.constant), 0]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.nil)]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.constant), 1]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(3333)

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10)
	assert av.stack_pop() == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_for_if_else_tail_expr() {
	mut av, acl, acf := asserts.compile_code('if true { 10 } else { 20 } 3333')!

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 15

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 2..6] == [u8(OpCode.constant), 0]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0009
	assert acl.fun.chunk.code[9..11] == [u8(OpCode.constant), 1]
	//  // 0011
	// assert acl.fun.chunk.code[11..12] == [u8(OpCode.pop)]
	// 0011
	assert acl.fun.chunk.code[11..13] == [u8(OpCode.constant), 2]
	// code.Make(code.OpConstant, 2),
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.pop)]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(20)
	assert acl.fun.chunk.constants[2] == Value(3333)

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10)
	assert av.stack_pop() == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
