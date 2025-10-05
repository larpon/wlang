import w.vm { OpCode, Value }
import w.asserts

fn expect_failed_assert(car []string) ! {
	for code in car {
		mut av, af, ac := asserts.compile_code(code)!
		// dump(k)
		// av.disassemble('${code}', af.chunk)
		// dump(af.chunk.code)
		asserts.call_and_run(mut av, af, ac) or {
			assert err.msg().contains('assert failed')
			assert av.stack_last_popped() == Value(false)
			continue
		}
		// dump(av.stack_ip)
		av.disassemble('${code}', af.chunk)
		dump(af.chunk.code)
		assert false, 'unexpected pass of `${code}`'
	}
}

fn expect_pass_assert(car []string) ! {
	for code in car {
		mut av, af, ac := asserts.compile_code(code)!
		// dump(k)
		// av.disassemble('${code}', af.chunk)
		// dump(af.chunk.code)
		asserts.call_and_run(mut av, af, ac) or {
			// dump(av.stack_ip)
			av.disassemble('${code}', af.chunk)
			dump(af.chunk.code)
			return err
		}
		assert av.stack_last_popped() == Value(true)
	}
}

fn test_assert_statements_assert_correctly() {
	code_and_result_assert_fail := [
		'assert 6 != 6',
		'assert 4 > 5',
		'assert false',
		'assert 10 <= 9',
		'assert 100 >= 999',
		'assert "monkey" == ""',
		'assert "" != ""',
	]
	expect_failed_assert(code_and_result_assert_fail)!

	code_and_result_assert_pass := [
		'assert true',
		'assert 5 != 6',
		'assert 5 == 5',
		'assert 4 < 5',
		'assert 10 > 5',
		'assert 10 >= 9',
		'assert 100 <= 999',
		'assert "" == ""',
	]
	expect_pass_assert(code_and_result_assert_pass)!
}

fn test_chunk_state_of_assert_with_less_than() ! {
	code := 'assert 1 < 2'
	mut av, af, ac := asserts.compile_code(code)!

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

	asserts.call_and_run(mut av, af, ac)!

	assert av.stack_last_popped() == Value(true)
	assert av.stack_pop() == Value(af)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_assert_with_greater_than() ! {
	code := 'assert 1 > 2'
	mut av, af, ac := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
	// dump(af.chunk.code)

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

	asserts.call_and_run(mut av, af, ac) or {
		assert err.msg().contains('assert failed')
		assert av.stack_last_popped() == Value(false)
		assert av.stack_pop() == Value(af)
		assert av.stack_ip == 0
		return
	}
	assert false
}
