module vm

fn compile_code(code string) !(VM, Fn, Config) {
	mut v := make()
	c := Config{
		source: code
	}
	f := v.compile(c) or { return error('VM.compile failed: ${err.msg()}') }
	if v.errors.len > 0 {
		mut err_txt := ''
		for error in v.errors {
			err_txt += error.location.path + ': ' + error.text + '\n'
			// eprintln(error)
		}
		return error(err_txt)
	}
	$if debug_dump ? {
		dump(f)
	}
	return v, f, c
}

fn expect_last_pop_value(car map[string]Value) ! {
	for k, v in car {
		mut av, af, ac := compile_code(k)!
		av.call_and_run(af, ac)!
		// dump(av.stack_ip)
		if av.stack[av.stack_ip] != v {
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
		}
		assert av.stack_last_popped() == v, ' for "${k}"'
	}
}

fn test_vm_state_bool_expressions() {
	vm_compile_t_bool_1()!
	vm_compile_t_bool_2()!
	vm_compile_t_bool_3()!
	vm_compile_t_bool_4()!
	vm_compile_t_bool_5()!
	vm_compile_t_bool_6()!
	vm_compile_t_bool_7()!
}

fn test_boolean_results() {
	code_and_result := {
		'true':                                    Value(true)
		'!true':                                   Value(false)
		'false':                                   Value(false)
		'true == false':                           Value(false)
		'false == false':                          Value(true)
		'true != false':                           Value(true)
		// 'true && true':          Value(true)
		// 'true || true':          Value(true)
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
		// '-(1 > 2) == true':                         Value(false) //TODO:should be a type mismatch error, currently Value = 0
		// '!5':               Value(false) //TODO:should be a type mismatch error, currently Value = 0
		'!!true':                                  Value(true)
		'!!false':                                 Value(false)
		// '!!5':              Value(true)  //TODO:should be a type mismatch error, currently Value = 0
		'(10 + 50 + -5 - 5 * 2 / 2) < (100 - 35)': Value(true)
		// '!(if false { 5 })':                       Value(true) // TODO: the inner if expr correctly leaves a Nil on the stack, force an `else` in such cases?
	}
	expect_last_pop_value(code_and_result)!
}

fn vm_compile_t_bool_1() ! {
	mut av, af, ac := compile_code('1 > 2')!
	assert af.chunk.code.len == 7
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.gt)]
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	assert af.chunk.code[6..7] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_bool_2() ! {
	mut av, af, ac := compile_code('3 >= 2')!
	assert af.chunk.code.len == 8
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..6] == [u8(OpCode.lt), u8(OpCode.not)]
	assert af.chunk.code[6..7] == [u8(OpCode.pop)]
	assert af.chunk.code[7..8] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(3)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_bool_3() ! {
	mut av, af, ac := compile_code('4 <= 3')!
	assert af.chunk.code.len == 8
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..6] == [u8(OpCode.gt), u8(OpCode.not)]
	assert af.chunk.code[6..7] == [u8(OpCode.pop)]
	assert af.chunk.code[7..8] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(4)
	assert af.chunk.constants[1] == Value(3)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_bool_4() ! {
	mut av, af, ac := compile_code('14 != 30')!
	assert af.chunk.code.len == 8
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..6] == [u8(OpCode.eq), u8(OpCode.not)]
	assert af.chunk.code[6..7] == [u8(OpCode.pop)]
	assert af.chunk.code[7..8] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(14)
	assert af.chunk.constants[1] == Value(30)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_bool_5() ! {
	mut av, af, ac := compile_code('140 == 300')!
	assert af.chunk.code.len == 7
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.eq)]
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	assert af.chunk.code[6..7] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(140)
	assert af.chunk.constants[1] == Value(300)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_bool_6() ! {
	mut av, af, ac := compile_code('!true')!
	// av.disassemble('${@FN}', af.chunk)
	assert af.chunk.code.len == 4
	assert af.chunk.code[0..1] == [u8(OpCode.true)]
	assert af.chunk.code[1..2] == [u8(OpCode.not)]
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	assert af.chunk.code[3..4] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 0

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(false)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_bool_7() ! {
	mut av, af, ac := compile_code('!(5 - 4 > 3 * 2 != !true)')! // true

	av.disassemble('${@FN} ("${ac.source}")', af.chunk)
	dump(af.chunk.code)

	assert af.chunk.code.len == 18

	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.subtract)]
	assert af.chunk.code[5..7] == [u8(OpCode.constant), 2]
	assert af.chunk.code[7..9] == [u8(OpCode.constant), 3]
	assert af.chunk.code[9..10] == [u8(OpCode.multiply)]
	assert af.chunk.code[10..11] == [u8(OpCode.gt)]
	assert af.chunk.code[11..12] == [u8(OpCode.true)]
	assert af.chunk.code[12..13] == [u8(OpCode.not)]
	assert af.chunk.code[13..14] == [u8(OpCode.eq)]
	assert af.chunk.code[14..15] == [u8(OpCode.not)]
	assert af.chunk.code[15..16] == [u8(OpCode.not)]
	assert af.chunk.code[16..17] == [u8(OpCode.pop)]
	assert af.chunk.code[17..18] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 4
	assert af.chunk.constants[0] == Value(5)
	assert af.chunk.constants[1] == Value(4)
	assert af.chunk.constants[2] == Value(3)
	assert af.chunk.constants[3] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
