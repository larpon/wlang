import w.asserts
import w.bytecode { OpCode, Value }

fn test_last_popped_values_of_boolean_expressions() {
	code_and_result := {
		'true':                                    Value(true)
		'!true':                                   Value(false)
		'false':                                   Value(false)
		'true == false':                           Value(false)
		'false == false':                          Value(true)
		'true != false':                           Value(true)
		'1 > 2':                                   Value(false)
		'11 < 12':                                 Value(true)
		'3 >= 2':                                  Value(true)
		'4 <= 3':                                  Value(false)
		'14 != 30':                                Value(true)
		'140 == 300':                              Value(false)
		'42 == 42':                                Value(true)
		'1 < 2':                                   Value(true)
		'1 < 1':                                   Value(false)
		'1 > 1':                                   Value(false)
		'1 == 1':                                  Value(true)
		'1 != 1':                                  Value(false)
		'1 == 2':                                  Value(false)
		'1 != 2':                                  Value(true)
		'true == true':                            Value(true)
		'false != true':                           Value(true)
		'(1 < 2) == true':                         Value(true)
		'(1 < 2) == false':                        Value(false)
		'(1 > 2) == true':                         Value(false)
		'(1 > 2) == false':                        Value(true)
		'!false':                                  Value(true)
		'!!true':                                  Value(true)
		'!!false':                                 Value(false)
		'(10 + 50 + -5 - 5 * 2 / 2) < (100 - 35)': Value(true)
		'true && true':                            Value(true)
		'true || true':                            Value(true)
		// '!(if false { 5 })':                       Value(true) // TODO: the inner if expr correctly leaves a Nil on the stack, force an `else` in such cases?
		// 'a1 :: []f64{}; a2 :: []int{}; a1 == a2':     Value(false) // TODO: should be a CAT check error, types does not match
		// '!!5':              Value(true)  //TODO:should be a type mismatch error, currently Value = 0
		// '-(1 > 2) == true':                         Value(false) //TODO:should be a type mismatch error, currently Value = 0
		// '!5':               Value(false) //TODO:should be a type mismatch error, currently Value = 0
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_greater_than_expression() {
	mut av, acl, facts := asserts.compile_code('1 > 2')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.gt)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == Value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == Value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_greater_than_equal_expression() {
	mut av, acl, facts := asserts.compile_code('3 >= 2')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 14
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 12] == [u8(OpCode.lt), u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == Value(3)
	assert acl.fun.chunk.constants[const_offset + 1] == Value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_less_than_equal_expression() {
	mut av, acl, facts := asserts.compile_code('4 <= 3')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 14
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 12] == [u8(OpCode.gt), u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == Value(4)
	assert acl.fun.chunk.constants[const_offset + 1] == Value(3)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_not_equal_expression() {
	mut av, acl, facts := asserts.compile_code('14 != 30')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 14
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 12] == [u8(OpCode.eq), u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == Value(14)
	assert acl.fun.chunk.constants[const_offset + 1] == Value(30)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_equal_expression() {
	mut av, acl, facts := asserts.compile_code('140 == 300')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 13
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.eq)]
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == Value(140)
	assert acl.fun.chunk.constants[const_offset + 1] == Value(300)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_not_true() {
	mut av, acl, facts := asserts.compile_code('!true')!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	// av.disassemble('${@FN}', acl.fun.chunk)
	assert acl.fun.chunk.code.len == offset + 4
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.true)]
	assert acl.fun.chunk.code[offset + 1..offset + 2] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 2..offset + 3] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 3..offset + 4] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == const_offset + 0

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_complex_boolean_expression() {
	mut av, acl, facts := asserts.compile_code('!(5 - 4 > 3 * 2 != !true)')! // true

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ("${ac.source}")', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 30

	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.subtract)]
	assert acl.fun.chunk.code[offset + 11..offset + 16] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	assert acl.fun.chunk.code[offset + 16..offset + 21] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	assert acl.fun.chunk.code[offset + 21..offset + 22] == [u8(OpCode.multiply)]
	assert acl.fun.chunk.code[offset + 22..offset + 23] == [u8(OpCode.gt)]
	assert acl.fun.chunk.code[offset + 23..offset + 24] == [u8(OpCode.true)]
	assert acl.fun.chunk.code[offset + 24..offset + 25] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 25..offset + 26] == [u8(OpCode.eq)]
	assert acl.fun.chunk.code[offset + 26..offset + 27] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 27..offset + 28] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[offset + 28..offset + 29] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 29..offset + 30] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 4
	assert acl.fun.chunk.constants[const_offset + 0] == Value(5)
	assert acl.fun.chunk.constants[const_offset + 1] == Value(4)
	assert acl.fun.chunk.constants[const_offset + 2] == Value(3)
	assert acl.fun.chunk.constants[const_offset + 3] == Value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
