import w.asserts
import w.bytecode { OpCode, Value }

fn test_last_popped_values_of_if_else_stmts() {
	// if-statements (is_expr == false) pop their body values - the last
	// popped value reflects the branch that executed.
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
		// 'if 1 > 2 { 10 }':                      bc.c_nil
		// 'if false { 10 }':                      bc.c_nil
		// 'if false { 10 } else if false { 20 }': bc.c_nil
		// 'if ((if false { 10 })) { 10 } else { 20 }': Value(20) // TODO: odd case, the inner if leaves a nil on the stack and would thus be a runtime error, force an `else` in such cases
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_for_if_tail_expr() {
	mut av, acl, facts := asserts.compile_code('if true { 10 } 3333')!

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 26
	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..12] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.pop)]
	// 0019
	assert acl.fun.chunk.code[19..24] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0024
	assert acl.fun.chunk.code[24..25] == [u8(OpCode.pop)]
	// 0025
	assert acl.fun.chunk.code[25..26] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(3333)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_for_if_else_tail_expr() {
	mut av, acl, facts := asserts.compile_code('if true { 10 } else { 20 } 3333')!

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 32

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..12] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.pop)]
	// 0019
	assert acl.fun.chunk.code[19..24] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0024
	assert acl.fun.chunk.code[24..25] == [u8(OpCode.pop)]
	// 0025
	assert acl.fun.chunk.code[25..30] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0030
	assert acl.fun.chunk.code[30..31] == [u8(OpCode.pop)]
	// 0031
	assert acl.fun.chunk.code[31..32] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(20)
	assert acl.fun.chunk.constants[2] == Value(3333)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
