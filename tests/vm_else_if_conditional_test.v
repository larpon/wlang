import w.vm { OpCode, Value }
import w.asserts

fn test_popped_values_of_if_else_conditional_expressions() {
	code_and_result := {
		'if true { 10 } else if true { 20 } else { 30 }':                                            Value(10)
		'if false { 10 } else if true { 20 } else { 30 }':                                           Value(20)
		'if false { 10 } else if false { 20 } else { 30 }':                                          Value(30)
		'if false { 10 } else if false { 20 } else if false { 30 } else { 40 }':                     Value(40)
		'if false { 10 } else if false { 20 } else if true { 30 } else if false { 40 } else { 50 }': Value(30)
		'if true { 10 } else if true { 20 } else if true { 30 } else if true { 40 } else { 50 }':    Value(10)
		'if 1 > 2  { 10 } else if 2 > 1 { 20 } else { 30 }':                                         Value(20)
	}
	asserts.expect_popped_value(code_and_result)!
}

fn test_chunk_state_of_if_with_else_if_branches_and_tail_expression() {
	// code1 := 'if true { 10 } else { 20 } 3333'
	// mut a1v, a1f, a1c := asserts.compile_code(code1)!
	//
	// a1v.disassemble('${@FN} ==\n== ${code1}', a1f.chunk)

	code := 'if true { 10 } else if true { 20 } 3333'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 23

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 2..6] == [u8(OpCode.constant), 0]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_relative)] //, X, X]
	// assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.true)]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert acl.fun.chunk.code[10..13] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0013
	assert acl.fun.chunk.code[11 + 2..15] == [u8(OpCode.constant), 1]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.jump_relative)] //, X, X]
	// assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.nil)]
	// 0019
	assert acl.fun.chunk.code[19..21] == [u8(OpCode.constant), 2]
	// 0021
	assert acl.fun.chunk.code[21..22] == [u8(OpCode.pop)]
	// 0022
	assert acl.fun.chunk.code[22..23] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(20)
	assert acl.fun.chunk.constants[2] == Value(3333)

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10) // value of statement(s) in first `true` branch
	assert av.stack_pop() == Value(true) // value of if expressions *condition*
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_if_with_else_if_branches_an_else_and_tail_expression() {
	// Tests that the second "else if true" branch is not evaluated since the first branch is `true`
	mut av, acl, acf := asserts.compile_code('if true { 10 } else if true { 20 } else { 30 } 3333')!

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 24

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 0]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_relative)] //, X, X]
	// assert acl.fun.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.true)]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert acl.fun.chunk.code[10..13] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0013
	assert acl.fun.chunk.code[11 + 2..15] == [u8(OpCode.constant), 1]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.jump_relative)] //, X, X]
	// 0018
	assert acl.fun.chunk.code[16 + 2..20] == [u8(OpCode.constant), 2]
	// 0020
	assert acl.fun.chunk.code[20..22] == [u8(OpCode.constant), 3]
	// 0022
	assert acl.fun.chunk.code[22..23] == [u8(OpCode.pop)]
	// 0023
	assert acl.fun.chunk.code[23..24] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(20)
	assert acl.fun.chunk.constants[2] == Value(30)
	assert acl.fun.chunk.constants[3] == Value(3333)

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10) // value of statement(s) in first `true` branch
	assert av.stack_pop() == Value(true) // value of if expressions *condition*
	assert av.stack_pop() == Value(acl) // function call
	assert av.stack_ip == 0
}
