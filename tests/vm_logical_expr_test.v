import w.bytecode { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_logical_expressions() {
	code_and_result_last_pop := {
		'false || true':  Value(true)
		'true || false':  Value(true)
		'false || false': Value(false)
		'true || true':   Value(true)
		'false && true':  Value(false)
		'true && false':  Value(false)
		'false && false': Value(false)
		'true && true':   Value(true)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}

fn test_chunk_state_of_logical_or_expression_1() {
	code := 'false || true'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_true)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 4..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_or_expression_2() {
	code := 'true || true'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_true)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 4..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_or_expression_3() {
	code := 'false || false'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_true)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 4..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.false)]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_1() {
	code := 'false && true'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 4..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_2() {
	code := 'true && true'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 4..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_3() {
	code := 'false && false'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[2 + 4..7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.false)]
	// 0008
	assert acl.fun.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
