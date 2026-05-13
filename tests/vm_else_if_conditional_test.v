import w.asserts
import w.bytecode { OpCode, Value }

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
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_if_with_else_if_branches_and_tail_expression() {
	code := 'if true { 10 } else if true { 20 } 3333'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 45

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
	assert acl.fun.chunk.code[19..20] == [u8(OpCode.true)]
	// 0020
	assert acl.fun.chunk.code[20..21] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0025
	assert acl.fun.chunk.code[25..26] == [u8(OpCode.pop)]
	// 0026
	assert acl.fun.chunk.code[26..31] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0031
	assert acl.fun.chunk.code[31..32] == [u8(OpCode.pop)]
	// 0032
	assert acl.fun.chunk.code[32..33] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0037
	assert acl.fun.chunk.code[37..38] == [u8(OpCode.pop)]
	// 0038
	assert acl.fun.chunk.code[38..43] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0043
	assert acl.fun.chunk.code[43..44] == [u8(OpCode.pop)]
	// 0044
	assert acl.fun.chunk.code[44..45] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(20)
	assert acl.fun.chunk.constants[2] == Value(3333)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_if_with_else_if_branches_an_else_and_tail_expression() {
	// Tests that the second "else if true" branch is not evaluated since the first branch is `true`
	mut av, acl, facts := asserts.compile_code('if true { 10 } else if true { 20 } else { 30 } 3333')!

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 51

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
	assert acl.fun.chunk.code[19..20] == [u8(OpCode.true)]
	// 0020
	assert acl.fun.chunk.code[20..21] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0025
	assert acl.fun.chunk.code[25..26] == [u8(OpCode.pop)]
	// 0026
	assert acl.fun.chunk.code[26..31] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0031
	assert acl.fun.chunk.code[31..32] == [u8(OpCode.pop)]
	// 0032
	assert acl.fun.chunk.code[32..33] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0037
	assert acl.fun.chunk.code[37..38] == [u8(OpCode.pop)]
	// 0038
	assert acl.fun.chunk.code[38..43] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0043
	assert acl.fun.chunk.code[43..44] == [u8(OpCode.pop)]
	// 0044
	assert acl.fun.chunk.code[44..49] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0049
	assert acl.fun.chunk.code[49..50] == [u8(OpCode.pop)]
	// 0050
	assert acl.fun.chunk.code[50..51] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(10)
	assert acl.fun.chunk.constants[1] == Value(20)
	assert acl.fun.chunk.constants[2] == Value(30)
	assert acl.fun.chunk.constants[3] == Value(3333)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(acl) // function call
	assert av.stack_ip == 0
}
