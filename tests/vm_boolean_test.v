import w.asserts
import w.bytecode { OpCode, Value }

fn test_last_popped_values_of_boolean_expressions() {
	code_and_result := {
		'true':                                       Value(true)
		'!true':                                      Value(false)
		'false':                                      Value(false)
		'true == false':                              Value(false)
		'false == false':                             Value(true)
		'true != false':                              Value(true)
		'1 > 2':                                      Value(false)
		'11 < 12':                                    Value(true)
		'3 >= 2':                                     Value(true)
		'4 <= 3':                                     Value(false)
		'14 != 30':                                   Value(true)
		'140 == 300':                                 Value(false)
		'42 == 42':                                   Value(true)
		'1 < 2':                                      Value(true)
		'1 < 1':                                      Value(false)
		'1 > 1':                                      Value(false)
		'1 == 1':                                     Value(true)
		'1 != 1':                                     Value(false)
		'1 == 2':                                     Value(false)
		'1 != 2':                                     Value(true)
		'true == true':                               Value(true)
		'false != true':                              Value(true)
		'(1 < 2) == true':                            Value(true)
		'(1 < 2) == false':                           Value(false)
		'(1 > 2) == true':                            Value(false)
		'(1 > 2) == false':                           Value(true)
		'!false':                                     Value(true)
		'!!true':                                     Value(true)
		'!!false':                                    Value(false)
		'(10 + 50 + -5 - 5 * 2 / 2) < (100 - 35)':    Value(true)
		// TODO: array equality should compare elements, not data pointers - currently returns false for separately allocated empty arrays
		'a1 :: []int{}; a2 :: []int{}; a1 == a2':     Value(true)
		'a1 :: [1, 2, 3]; a2 :: [1, 2, 3]; a1 == a2': Value(true)
		'a1 :: [3, 2, 1]; a2 :: [1, 2, 3]; a1 != a2': Value(true)
		'a1 :: [1, 2, 3]; a2 :: [1, 2, 3]; a1 != a2': Value(false)
		'a1 :: [3, 2, 1]; a2 :: [1, 2, 3]; a1 == a2': Value(false)
		'a1 :: [1]; a2 :: ["1"]; a1 == a2':           Value(false) // TODO: should be a CAT check error, types does not match
		// '!(if false { 5 })':                       Value(true) // TODO: the inner if expr correctly leaves a Nil on the stack, force an `else` in such cases?
		// '[1, 2, 3] == [1, 2, 3]':                  Value(true) // TODO generates no .eq operator...
		// 'a1 :: []f64{}; a2 :: []int{}; a1 == a2':     Value(false) // TODO: should be a CAT check error, types does not match
		// '!!5':              Value(true)  //TODO:should be a type mismatch error, currently Value = 0
		// 'true && true':          Value(true) // TODO: implement
		// 'true || true':          Value(true) // TODO: implement
		// '-(1 > 2) == true':                         Value(false) //TODO:should be a type mismatch error, currently Value = 0
		// '!5':               Value(false) //TODO:should be a type mismatch error, currently Value = 0
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_greater_than_expression() {
	mut av, acl, facts := asserts.compile_code('1 > 2')!
	assert acl.fun.chunk.code.len == 7
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert acl.fun.chunk.code[4..5] == [u8(OpCode.gt)]
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_greater_than_equal_expression() {
	mut av, acl, facts := asserts.compile_code('3 >= 2')!
	assert acl.fun.chunk.code.len == 8
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.lt), u8(OpCode.not)]
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(3)
	assert acl.fun.chunk.constants[1] == Value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_less_than_equal_expression() {
	mut av, acl, facts := asserts.compile_code('4 <= 3')!
	assert acl.fun.chunk.code.len == 8
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.gt), u8(OpCode.not)]
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(4)
	assert acl.fun.chunk.constants[1] == Value(3)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_not_equal_expression() {
	mut av, acl, facts := asserts.compile_code('14 != 30')!
	assert acl.fun.chunk.code.len == 8
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.eq), u8(OpCode.not)]
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[7..8] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(14)
	assert acl.fun.chunk.constants[1] == Value(30)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_equal_expression() {
	mut av, acl, facts := asserts.compile_code('140 == 300')!
	assert acl.fun.chunk.code.len == 7
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert acl.fun.chunk.code[4..5] == [u8(OpCode.eq)]
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[6..7] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] == Value(140)
	assert acl.fun.chunk.constants[1] == Value(300)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_not_true() {
	mut av, acl, facts := asserts.compile_code('!true')!
	// av.disassemble('${@FN}', acl.fun.chunk)
	assert acl.fun.chunk.code.len == 4
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.true)]
	assert acl.fun.chunk.code[1..2] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[2..3] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[3..4] == [u8(OpCode.return)]
	assert acl.fun.chunk.constants.len == 0

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_complex_boolean_expression() {
	mut av, acl, facts := asserts.compile_code('!(5 - 4 > 3 * 2 != !true)')! // true

	// av.disassemble('${@FN} ("${ac.source}")', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 18

	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert acl.fun.chunk.code[4..5] == [u8(OpCode.subtract)]
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.constant), 2]
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 3]
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.multiply)]
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.gt)]
	assert acl.fun.chunk.code[11..12] == [u8(OpCode.true)]
	assert acl.fun.chunk.code[12..13] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[13..14] == [u8(OpCode.eq)]
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.not)]
	assert acl.fun.chunk.code[16..17] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[17..18] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(5)
	assert acl.fun.chunk.constants[1] == Value(4)
	assert acl.fun.chunk.constants[2] == Value(3)
	assert acl.fun.chunk.constants[3] == Value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
