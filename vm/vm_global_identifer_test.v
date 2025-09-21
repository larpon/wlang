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
		// dump(k)
		// av.disassemble('${k}', af.chunk)
		// dump(af.chunk.code)
		av.call_and_run(af, ac)!
		// dump(av.stack_ip)
		if av.stack[av.stack_ip] != v {
			av.disassemble('${k}', af.chunk)
			dump(af.chunk.code)
		}
		assert av.stack_last_popped() == v, ' for "${k}"'
	}
}

fn expect_popped_value(car map[string]Value) ! {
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

fn test_vm_state_expressions() {
	vm_compile_t_1()!
	vm_compile_t_2()!
	vm_compile_t_3()!
	vm_compile_t_4()!
}

fn test_results() {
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
	expect_last_pop_value(code_and_result_last_pop)!

	code_and_result_pop := {
		'x := 5 * 5; if x > 10 { y := x * 2; y }': Value(50)
	}
	expect_popped_value(code_and_result_pop)!
}

fn vm_compile_t_1() ! {
	code := 'one := 1; two := 2'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 9

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert af.chunk.code[6..8] == [u8(OpCode.set_global), 3]
	// 0008
	assert af.chunk.code[8..9] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 4
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value('one')
	assert af.chunk.constants[2] == Value(2)
	assert af.chunk.constants[3] == Value('two')

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(2)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_2() ! {
	code := 'one := 1; one'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 8

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.pop)]
	// 0007
	assert af.chunk.code[7..8] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value('one')

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_3() ! {
	code := 'one := 1; two := one; two'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 12

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert af.chunk.code[6..8] == [u8(OpCode.set_global), 2]
	// 0008
	assert af.chunk.code[8..10] == [u8(OpCode.get_global), 2]
	// 0010
	assert af.chunk.code[10..11] == [u8(OpCode.pop)]
	// 0011
	assert af.chunk.code[11..12] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 3
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value('one')
	assert af.chunk.constants[2] == Value('two')

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_4() ! {
	code := 'one := 21; two := one; one + two'
	mut av, af, ac := compile_code(code)!

	av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	dump(af.chunk.code)

	assert af.chunk.code.len == 15

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.get_global), 1]
	// 0006
	assert af.chunk.code[6..8] == [u8(OpCode.set_global), 2]
	// 0008
	assert af.chunk.code[8..10] == [u8(OpCode.get_global), 1]
	// 0010
	assert af.chunk.code[10..12] == [u8(OpCode.get_global), 2]
	// 0012
	assert af.chunk.code[12..13] == [u8(OpCode.add)]
	// 0013
	assert af.chunk.code[13..14] == [u8(OpCode.pop)]
	// 0014
	assert af.chunk.code[14..15] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 3
	assert af.chunk.constants[0] == Value(21)
	assert af.chunk.constants[1] == Value('one')
	assert af.chunk.constants[2] == Value('two')

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(42)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
