import w.vm { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_global_declared_idents() {
	code_and_result_last_pop := {
		'one := 1; one':                         Value(1)
		'one := 1; two := 2; one + two':         Value(3)
		'one := 1; two := one + one; one + two': Value(3)
		'x :: 33; y :: 66; z := x + y; z':       Value(99)
		'x :: 3; y := 7; y = x; y':              Value(3)
		// TODO: verify that a correct error is given:
		// 'x :: 3; y :: 7; y = x; y': <error: can not assign to const value "y". Use `:=` to declare a variable mutable>
		// 'x = 33; y :: 66; z := x + y; z': <error: can not assign to undeclared variable. Use `:=` (mutable) or `::` (const) to declare a variable>
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!

	code_and_result_pop := {
		'x := 5 * 5; if x > 10 { y := x * 2; y }': Value(50)
	}
	asserts.expect_popped_value(code_and_result_pop)!
}

fn test_chunk_state_of_two_mutable_global_idents() {
	code := 'one := 1; two := 2'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 9

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 3]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value('one')
	assert acl.fun.chunk.constants[2] == Value(2)
	assert acl.fun.chunk.constants[3] == Value('two')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(2)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_mutable_global_ident() {
	code := 'one := 1; one'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 8

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value('one')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_two_mutable_global_idents_with_tail_literal_expression() {
	code := 'one := 1; two := one; two'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 12

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 2]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.get_global), 2]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.pop)]
	// 0011
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value('one')
	assert acl.fun.chunk.constants[2] == Value('two')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_two_mutable_global_idents_with_tail_expression() {
	code := 'one := 21; two := one; one + two'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 15

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 2]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.get_global), 1]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.get_global), 2]
	// 0012
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.add)]
	// 0013
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.pop)]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3
	assert acl.fun.chunk.constants[0] == Value(21)
	assert acl.fun.chunk.constants[1] == Value('one')
	assert acl.fun.chunk.constants[2] == Value('two')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(42)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
