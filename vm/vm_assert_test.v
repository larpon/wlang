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

fn test_vm_state_expressions() {
	vm_compile_t_1()!
	vm_compile_t_2()!
}

fn test_results() {
	// code_and_result_last_pop := {
	// 	'assert "monkey" == ""':                 Value(false)
	// }
	// expect_last_pop_value(code_and_result_last_pop)!
}

fn vm_compile_t_1() ! {
	code := 'assert 1 < 2'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 7

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.lt)]
	// 0005
	assert af.chunk.code[5..6] == [u8(OpCode.assert)]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_2() ! {
	code := 'assert 1 > 2'
	mut av, af, ac := compile_code(code)!

	av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	dump(af.chunk.code)

	assert af.chunk.code.len == 7

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.gt)]
	// 0005
	assert af.chunk.code[5..6] == [u8(OpCode.assert)]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)

	av.call_and_run(af, ac) or {
		assert err.msg().contains('assert failed')
		assert av.stack_last_popped() == Value(false)
		assert av.stack_pop() == Value(af)
		assert av.stack_ip == 0
		return
	}
	assert false
}
