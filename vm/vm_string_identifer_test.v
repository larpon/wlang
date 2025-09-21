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
	code_and_result_last_pop := {
		'"monkey"':                 Value('monkey')
		'"mon" + "key"':            'monkey'
		"'mon' + " + '"key"':       'monkey'
		'"mon" + "key" + "banana"': 'monkeybanana'
	}
	expect_last_pop_value(code_and_result_last_pop)!
}

fn vm_compile_t_1() ! {
	code := '"monkey"'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 4

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 1
	assert af.chunk.constants[0] == Value('monkey')
	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value('monkey')
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_compile_t_2() ! {
	code := '"mon" + "key"'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 7

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.add)]
	// 0005
	assert af.chunk.code[5..6] == [u8(OpCode.pop)]
	// 0006
	assert af.chunk.code[6..7] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 2
	assert af.chunk.constants[0] == Value('mon')
	assert af.chunk.constants[1] == Value('key')
	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value('monkey')
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
