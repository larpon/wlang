import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_logical_expressions() {
	code_and_result_last_pop := {
		'false || true':  m.make_value(true)
		'true || false':  m.make_value(true)
		'false || false': m.make_value(false)
		'true || true':   m.make_value(true)
		'false && true':  m.make_value(false)
		'true && false':  m.make_value(false)
		'false && false': m.make_value(false)
		'true && true':   m.make_value(true)
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!
}

fn test_chunk_state_of_logical_or_expression_1() {
	code := 'false || true'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_true)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_or_expression_2() {
	code := 'true || true'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_true)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_or_expression_3() {
	code := 'false || false'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_true)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.false)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(false)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_1() {
	code := 'false && true'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(false)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_2() {
	code := 'true && true'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.true)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.true)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_logical_and_expression_3() {
	code := 'false && false'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 10

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.false)]
	// 0001
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.jump_if_false)] //, X, X]
	// 0004
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.false)]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.pop)]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 10] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0
	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(false)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
