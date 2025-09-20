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

fn expect_value(car map[string]Value) ! {
	for k, v in car {
		mut av, af, ac := compile_code(k)!
		// dump(k)
		// av.disassemble('${k}', af.chunk)
		// dump(af.chunk.code)
		av.call_and_run(af, ac)!
		// dump(av.stack_ip)
		if av.stack[av.stack_ip - 1] != v {
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
		}
		assert av.stack_pop() == v, ' for "${k}"'
	}
}

fn test_vm_state_conditional_expressions() {
	vm_compile_t_cond_1()!
	vm_compile_t_cond_2()!
}

fn test_conditional_results() {
	code_and_result := {
		'if true { 10 } else if true { 20 } else { 30 }':                                            Value(10)
		'if false { 10 } else if true { 20 } else { 30 }':                                           Value(20)
		'if false { 10 } else if false { 20 } else { 30 }':                                          Value(30)
		'if false { 10 } else if false { 20 } else if false { 30 } else { 40 }':                     Value(40)
		'if false { 10 } else if false { 20 } else if true { 30 } else if false { 40 } else { 50 }': Value(30)
		'if true { 10 } else if true { 20 } else if true { 30 } else if true { 40 } else { 50 }':    Value(10)
		'if 1 > 2  { 10 } else if 2 > 1 { 20 } else { 30 }':                                         Value(20)
	}
	expect_value(code_and_result)!
}

fn vm_compile_t_cond_1() ! {
	// code1 := 'if true { 10 } else { 20 } 3333'
	// mut a1v, a1f, a1c := compile_code(code1)!
	//
	// a1v.disassemble('${@FN} ==\n== ${code1}', a1f.chunk)
	// dump(a1f.chunk.code)

	code := 'if true { 10 } else if true { 20 } 3333'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 24

	// 0000
	assert af.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert af.chunk.code[1..2] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert af.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0004
	assert af.chunk.code[2 + 2..6] == [u8(OpCode.constant), 0]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.jump_relative)] //, X, X]
	// assert af.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0009
	assert af.chunk.code[9..10] == [u8(OpCode.true)]
	// 0010
	assert af.chunk.code[10..11] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert af.chunk.code[10..13] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0013
	assert af.chunk.code[11 + 2..15] == [u8(OpCode.constant), 1]
	// 0015
	assert af.chunk.code[15..16] == [u8(OpCode.jump_relative)] //, X, X]
	// assert af.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0018
	assert af.chunk.code[18..19] == [u8(OpCode.nil)]
	// 0019
	assert af.chunk.code[19..20] == [u8(OpCode.pop)]
	// 0020
	assert af.chunk.code[20..22] == [u8(OpCode.constant), 2]
	// 0022
	assert af.chunk.code[22..23] == [u8(OpCode.pop)]
	// 0023
	assert af.chunk.code[23..24] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 3
	assert af.chunk.constants[0] == Value(10)
	assert af.chunk.constants[1] == Value(20)
	assert af.chunk.constants[2] == Value(3333)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10) // value of statement(s) in first `true` branch
	assert av.stack_pop() == Value(true) // value of if expressions *condition*
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_cond_2() ! {
	// Tests that the second "else if true" branch is not evaluated since the first branch is `true`
	mut av, af, ac := compile_code('if true { 10 } else if true { 20 } else { 30 } 3333')!

	av.disassemble('${@FN}', af.chunk)
	dump(af.chunk.code)

	assert af.chunk.code.len == 24

	// 0000
	assert af.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert af.chunk.code[1..2] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert af.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.constant), 0]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.jump_relative)] //, X, X]
	// assert af.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, X, X]
	// 0009
	assert af.chunk.code[9..10] == [u8(OpCode.true)]
	// 0010
	assert af.chunk.code[10..11] == [u8(OpCode.jump_relative_if_false)] //, X, X]
	// assert af.chunk.code[10..13] == [u8(OpCode.jump_direct_if_false)] //, X, X]
	// 0013
	assert af.chunk.code[11 + 2..15] == [u8(OpCode.constant), 1]
	// 0015
	assert af.chunk.code[15..16] == [u8(OpCode.jump_relative)] //, X, X]
	// 0018
	assert af.chunk.code[16 + 2..20] == [u8(OpCode.constant), 2]
	// 0020
	assert af.chunk.code[20..22] == [u8(OpCode.constant), 3]
	// 0022
	assert af.chunk.code[22..23] == [u8(OpCode.pop)]
	// 0023
	assert af.chunk.code[23..24] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 4
	assert af.chunk.constants[0] == Value(10)
	assert af.chunk.constants[1] == Value(20)
	assert af.chunk.constants[2] == Value(30)
	assert af.chunk.constants[3] == Value(3333)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10) // value of statement(s) in first `true` branch
	assert av.stack_pop() == Value(true) // value of if expressions *condition*
	assert av.stack_pop() == Value(af) // function call
	assert av.stack_ip == 0
}
