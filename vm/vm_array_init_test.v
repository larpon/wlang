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

fn expect_instructions(code []u8, expected []u8) {
	for i, b in code {
		assert b == expected[i]
	}
	assert code.len == expected.len
}

fn test_vm_state_expressions() {
	vm_t_1()!
	vm_t_2()!
	vm_t_3()!
}

fn test_results() {
	code_and_result := {
		'[]int{}':               Value([]Value{})
		'[1, 2, 3]':             Value([Value(1), 2, 3])
		'[1 + 2, 3 * 4, 5 + 6]': Value([Value(3), 12, 11])
	}
	expect_last_pop_value(code_and_result)!
}

fn vm_t_1() ! {
	code := '[]int{}'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 4

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.array), 0]
	// 0002
	assert af.chunk.code[2..3] == [u8(OpCode.pop)]
	// 0003
	assert af.chunk.code[3..4] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 0

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value([]Value{})
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_t_2() ! {
	code := '[1, 2, 3]'
	mut av, af, ac := compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

	assert af.chunk.code.len == 10

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert af.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert af.chunk.code[6..8] == [u8(OpCode.array), 3]
	// 0008
	assert af.chunk.code[8..9] == [u8(OpCode.pop)]
	// 0009
	assert af.chunk.code[9..10] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 3
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)
	assert af.chunk.constants[2] == Value(3)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value([Value(1), 2, 3])
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn vm_t_3() ! {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, af, ac := compile_code(code)!

	av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	dump(af.chunk.code)

	assert af.chunk.code.len == 19

	// 0000
	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert af.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert af.chunk.code[4..5] == [u8(OpCode.add)]
	// 0005
	assert af.chunk.code[5..7] == [u8(OpCode.constant), 2]
	// 0007
	assert af.chunk.code[7..9] == [u8(OpCode.constant), 3]
	// 0009
	assert af.chunk.code[9..10] == [u8(OpCode.subtract)]
	// 0010
	assert af.chunk.code[10..12] == [u8(OpCode.constant), 4]
	// 0012
	assert af.chunk.code[12..14] == [u8(OpCode.constant), 5]
	// 0014
	assert af.chunk.code[14..15] == [u8(OpCode.multiply)]
	// 0015
	assert af.chunk.code[15..17] == [u8(OpCode.array), 3]
	// 0017
	assert af.chunk.code[17..18] == [u8(OpCode.pop)]
	// 0018
	assert af.chunk.code[18..19] == [u8(OpCode.return)]

	assert af.chunk.constants.len == 6
	assert af.chunk.constants[0] == Value(1)
	assert af.chunk.constants[1] == Value(2)
	assert af.chunk.constants[2] == Value(3)
	assert af.chunk.constants[3] == Value(4)
	assert af.chunk.constants[4] == Value(5)
	assert af.chunk.constants[5] == Value(6)

	av.call_and_run(af, ac)!

	assert av.stack_last_popped() == Value([Value(3), -1, 30])
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}
