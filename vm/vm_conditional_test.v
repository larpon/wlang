module vm

const debug_dump = false // true

fn compile_code(code string) !(VM, Fn, Config) {
	mut v := make()
	c := Config{
		source: code
		dump:   debug_dump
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
	if debug_dump {
		dump(f)
	}
	return v, f, c
}

fn expect_value(car map[string]Value) ! {
	for k, v in car {
		mut av, af, ac := compile_code(k)!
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
		'if true { 10 }':                Value(10)
		'if true { 10 } else { 20 }':    Value(10)
		'if false { 10 } else { 20 }':   Value(20)
		// 'if 1 { 10 }':                               Value(10) // TODO: type mismatch error
		'if 1 < 2 { 10 }':               Value(10)
		'if 1 < 2 { 10 } else { 20 }':   Value(10)
		'if 1 > 2 { 10 } else { 20 }':   Value(20)
		'if (1 < 2) { 10 }':             Value(10)
		'if (1 < 2) { 10 } else { 20 }': Value(10)
		'if (1 > 2) { 10 } else { 20 }': Value(20)
		'if 1 > 2 { 10 }':               Value(false)
		'if false { 10 }':               Value(false)
		// 'if ((if false { 10 })) { 10 } else { 20 }': Value(20) // TODO: odd case, should be checker error or evaluate to false?
	}
	expect_value(code_and_result)!
}

fn vm_compile_t_cond_1() ! {
	mut av, af, ac := compile_code('if true { 10 } 3333')!

	// av.disassemble('${@FN}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len >= 13 // TODO: "return" operations undecided at this point
	// 0000
	assert af.chunk.code[0..1] == [u8(OpCode.true)]
	// 0001
	assert af.chunk.code[1..2] == [u8(OpCode.jump_relative_if_false)] //, 0, 5]
	// assert af.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, 0, 5]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.constant), 0]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.jump_relative)] //, 0, 2]
	// assert af.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, 0, 2]
	// 0009
	assert af.chunk.code[9..10] == [u8(OpCode.nil)]
	// 0010
	assert af.chunk.code[10..11] == [u8(OpCode.pop)]
	// 0011
	assert af.chunk.code[11..13] == [u8(OpCode.constant), 1]
	// 0013
	assert af.chunk.code[13..14] == [u8(OpCode.pop)]
	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(10)
	assert af.chunk.constants[1] == Value(3333)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10)
	assert av.stack_pop() == Value(true)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_cond_2() ! {
	mut av, af, ac := compile_code('if true { 10 } else { 20 } 3333')!

	av.disassemble('${@FN}', af.chunk)
	dump(af.chunk.code)
	// assert af.chunk.code.len >= 14 // TODO: "return" operations undecided at this point

	// 0000
	assert af.chunk.code[0..1] == [u8(OpCode.true)]

	// 0001
	assert af.chunk.code[1..2] == [u8(OpCode.jump_relative_if_false)] //, 0, 5]
	// assert af.chunk.code[1..2] == [u8(OpCode.jump_direct_if_false)] //, 0, 5]

	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.constant), 0]

	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.jump_relative)] //, 0, 2]
	// assert af.chunk.code[6..7] == [u8(OpCode.jump_direct)] //, 0, 2]

	// 0009
	assert af.chunk.code[9..11] == [u8(OpCode.constant), 1]

	//  // 0011
	// assert af.chunk.code[11..12] == [u8(OpCode.pop)]

	// 0011
	assert af.chunk.code[11..13] == [u8(OpCode.constant), 2]
	// code.Make(code.OpConstant, 2),
	// 0014
	assert af.chunk.code[13..14] == [u8(OpCode.pop)]

	assert af.chunk.constants.len == 3
	assert af.chunk.constants[0] == Value(10)
	assert af.chunk.constants[1] == Value(20)
	assert af.chunk.constants[2] == Value(3333)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(3333)
	assert av.stack_pop() == Value(10)
	assert av.stack_pop() == Value(true)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
