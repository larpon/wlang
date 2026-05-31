import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_arithmetic_expressions() {
	code_and_result := {
		'1 - 2':                           m.make_value(-1)
		'1 * 2':                           m.make_value(2)
		'4 / 2':                           m.make_value(2)
		'50 / 2 * 2 + 10 - 5':             m.make_value(55)
		'2 + 50 / 2 - 10 - 5':             m.make_value(12)
		'5 + 5 + 5 + 5 - 10':              m.make_value(10)
		'2 * 2 * 2 * 2 * 2':               m.make_value(32)
		'5 * 2 + 10':                      m.make_value(20)
		'5 + 2 * 10':                      m.make_value(25)
		'5 * (2 + 10)':                    m.make_value(60)
		'1 - 200':                         m.make_value(-199)
		'1.0 - 1.0':                       m.make_value(0.0)
		'2.0 - 1.0':                       m.make_value(1.0)
		'2.0 / 2.0':                       m.make_value(1.0)
		'2.5 * 2.0':                       m.make_value(5.0)
		'0.5 + 2.0':                       m.make_value(2.5)
		'(-1 + 2) * 3 - -4':               m.make_value(7)
		'-(1 + 2)':                        m.make_value(-3)
		'-5':                              m.make_value(-5)
		'-10':                             m.make_value(-10)
		'-50 + 100 + -50':                 m.make_value(0)
		'(5 + 10 * 2 + 15 / 3) * 2 + -10': m.make_value(50)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_number_literal() {
	mut av, acl, facts := asserts.compile_code('1')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 7
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 6] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(1)
	assert av.stack_top() == av.make_value(acl)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_negate_op_literal() {
	mut av, acl, facts := asserts.compile_code('-1')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	// av.disassemble('${@FN}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 8
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 6] == [u8(OpCode.negate)]
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 7..offset + 8] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(-1)
	assert av.stack_top() == av.make_value(acl)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_number_literal_2() {
	mut av, acl, facts := asserts.compile_code('2')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 7
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 6] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 6..offset + 7] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(2)
	assert av.stack_top() == av.make_value(acl)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_addition_expression() {
	mut av, acl, facts := asserts.compile_code('1 + 2')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.add)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(3)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_subtraction_expression() {
	mut av, acl, facts := asserts.compile_code('4 - 2')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.subtract)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(4)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(2)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_multiplication_expression() {
	mut av, acl, facts := asserts.compile_code('2 * 3')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.multiply)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(2)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(3)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(6)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_division_expression() {
	mut av, acl, facts := asserts.compile_code('14 / 2')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.divide)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(14)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(7)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_negation_expression() {
	mut av, acl, facts := asserts.compile_code('-(1 + 2)')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	// av.disassemble('${@FN}', acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 14
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.add)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.negate)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(-3)
	assert av.stack_ip == 1
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
