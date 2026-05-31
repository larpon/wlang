import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

fn test_popped_values_of_if_else_conditional_expressions() {
	code_and_result := {
		'if true { 10 } else if true { 20 } else { 30 }':                                            m.make_value(10)
		'if false { 10 } else if true { 20 } else { 30 }':                                           m.make_value(20)
		'if false { 10 } else if false { 20 } else { 30 }':                                          m.make_value(30)
		'if false { 10 } else if false { 20 } else if false { 30 } else { 40 }':                     m.make_value(40)
		'if false { 10 } else if false { 20 } else if true { 30 } else if false { 40 } else { 50 }': m.make_value(30)
		'if true { 10 } else if true { 20 } else if true { 30 } else if true { 40 } else { 50 }':    m.make_value(10)
		'if 1 > 2  { 10 } else if 2 > 1 { 20 } else { 30 }':                                         m.make_value(20)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_if_with_else_if_branches_and_tail_expression() {
	code := 'if true { 10 } else if true { 20 } 3333'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 45

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 12] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0018
	assert acl.fun.chunk.code[offset + 18..offset + 19] == [u8(OpCode.pop)]
	// 0019
	assert acl.fun.chunk.code[offset + 19..offset + 20] == [u8(OpCode.true)]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0025
	assert acl.fun.chunk.code[offset + 25..offset + 26] == [u8(OpCode.pop)]
	// 0026
	assert acl.fun.chunk.code[offset + 26..offset + 31] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0031
	assert acl.fun.chunk.code[offset + 31..offset + 32] == [u8(OpCode.pop)]
	// 0032
	assert acl.fun.chunk.code[offset + 32..offset + 33] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0037
	assert acl.fun.chunk.code[offset + 37..offset + 38] == [u8(OpCode.pop)]
	// 0038
	assert acl.fun.chunk.code[offset + 38..offset + 43] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0043
	assert acl.fun.chunk.code[offset + 43..offset + 44] == [u8(OpCode.pop)]
	// 0044
	assert acl.fun.chunk.code[offset + 44..offset + 45] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 3
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(10)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(20)
	assert acl.fun.chunk.constants[const_offset + 2] == m.make_value(3333)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(3333)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_if_with_else_if_branches_an_else_and_tail_expression() {
	// Tests that the second "else if true" branch is not evaluated since the first branch is `true`
	mut av, acl, facts := asserts.compile_code('if true { 10 } else if true { 20 } else { 30 } 3333')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 51

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 12] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0018
	assert acl.fun.chunk.code[offset + 18..offset + 19] == [u8(OpCode.pop)]
	// 0019
	assert acl.fun.chunk.code[offset + 19..offset + 20] == [u8(OpCode.true)]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.jump_if_false)] //, X, X, X, X]
	// 0025
	assert acl.fun.chunk.code[offset + 25..offset + 26] == [u8(OpCode.pop)]
	// 0026
	assert acl.fun.chunk.code[offset + 26..offset + 31] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0031
	assert acl.fun.chunk.code[offset + 31..offset + 32] == [u8(OpCode.pop)]
	// 0032
	assert acl.fun.chunk.code[offset + 32..offset + 33] == [u8(OpCode.jump)] //, X, X, X, X]
	// 0037
	assert acl.fun.chunk.code[offset + 37..offset + 38] == [u8(OpCode.pop)]
	// 0038
	assert acl.fun.chunk.code[offset + 38..offset + 43] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0043
	assert acl.fun.chunk.code[offset + 43..offset + 44] == [u8(OpCode.pop)]
	// 0044
	assert acl.fun.chunk.code[offset + 44..offset + 49] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0049
	assert acl.fun.chunk.code[offset + 49..offset + 50] == [u8(OpCode.pop)]
	// 0050
	assert acl.fun.chunk.code[offset + 50..offset + 51] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 4
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(10)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(20)
	assert acl.fun.chunk.constants[const_offset + 2] == m.make_value(30)
	assert acl.fun.chunk.constants[const_offset + 3] == m.make_value(3333)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(3333)
	assert av.stack_pop() == av.make_value(acl) // function call
	assert av.stack_ip == 0
}
