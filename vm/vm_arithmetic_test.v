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

fn test_vm_state_arithmetic_expressions() {
	vm_compile_t1()!
	vm_compile_t1_neg()!
	vm_compile_t2()!
	vm_compile_t3()!
	vm_compile_t4()!
	vm_compile_t5()!
	vm_compile_t6()!
	vm_compile_t7()!
}

fn test_arithmetic_results() {
	code_and_result := {
		'1 - 2':                           Value(-1)
		'1 * 2':                           Value(2)
		'4 / 2':                           Value(2)
		'50 / 2 * 2 + 10 - 5':             Value(55)
		'5 + 5 + 5 + 5 - 10':              Value(10)
		'2 * 2 * 2 * 2 * 2':               Value(32)
		'5 * 2 + 10':                      Value(20)
		'5 + 2 * 10':                      Value(25)
		'5 * (2 + 10)':                    Value(60)
		'1 - 200':                         Value(-199)
		'1.0 - 1.0':                       Value(0.0)
		'2.0 - 1.0':                       Value(1.0)
		'2.0 / 2.0':                       Value(1.0)
		'2.5 * 2.0':                       Value(5.0)
		'0.5 + 2.0':                       Value(2.5)
		'(-1 + 2) * 3 - -4':               Value(7)
		'-(1 + 2)':                        Value(-3)
		'-5':                              Value(-5)
		'-10':                             Value(-10)
		'-50 + 100 + -50':                 Value(0)
		'(5 + 10 * 2 + 15 / 3) * 2 + -10': Value(50)
	}
	expect_last_pop_value(code_and_result)!
}

fn vm_compile_t1() ! {
	mut av, af, ac := compile_code('1')!
	assert af.chunk.code.len == 4
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	assert af.chunk.code[3..4] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] == Value(1)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_top() == Value(af)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t1_neg() ! {
	mut av, af, ac := compile_code('-1')!
	// av.disassemble('${@FN}', af.chunk)
	// dump(af.chunk.code)
	assert af.chunk.code.len == 5
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..3] == [u8(OpCode.negate)]
	assert af.chunk.code[3..4] == [u8(OpCode.pop)]
	assert af.chunk.code[4..5] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] == Value(1)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(-1)
	assert av.stack_top() == Value(af)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t2() ! {
	mut av, af, ac := compile_code('2')!
	assert af.chunk.code.len == 4
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	assert af.chunk.code[3..4] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(2)
	assert av.stack_top() == Value(af)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t3() ! {
	mut av, af, ac := compile_code('1 + 2')!
	assert af.chunk.code.len == 7
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.add)]
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	assert af.chunk.code[6..7] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(3)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t4() ! {
	mut av, af, ac := compile_code('4 - 2')!
	assert af.chunk.code.len == 7
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.subtract)]
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	assert af.chunk.code[6..7] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(4)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(2)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t5() ! {
	mut av, af, ac := compile_code('2 * 3')!
	assert af.chunk.code.len == 7
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.multiply)]
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	assert af.chunk.code[6..7] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(2)
	assert af.chunk.constants[1] == Value(3)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(6)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t6() ! {
	mut av, af, ac := compile_code('14 / 2')!
	assert af.chunk.code.len == 7
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.divide)]
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	assert af.chunk.code[6..7] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(14)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(7)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t7() ! {
	mut av, af, ac := compile_code('-(1 + 2)')!
	av.disassemble('${@FN}', af.chunk)
	assert af.chunk.code.len == 8
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	assert af.chunk.code[4..5] == [u8(OpCode.add)]
	assert af.chunk.code[5..6] == [u8(OpCode.negate)]
	assert af.chunk.code[6..7] == [u8(OpCode.pop)]
	assert af.chunk.code[7..8] == [u8(OpCode.return)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(-3)
	assert av.stack_ip == 1
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
