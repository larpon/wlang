import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

fn expect_failed_assert(car []string) ! {
	for code in car {
		mut av, acl, facts := asserts.compile_code(code)!

		// av.disassemble('${code}', acl.fun.chunk)

		asserts.call_and_run(mut av, acl, facts) or {
			assert err.msg().contains('assert failed')
			assert av.stack_last_popped() == m.make_value(false)
			continue
		}

		av.disassemble('${code}', acl.fun.chunk)
		dump(acl.fun.chunk.code)
		assert false, 'unexpected pass of `${code}`'
	}
}

fn expect_pass_assert(car []string) ! {
	for code in car {
		mut av, acl, facts := asserts.compile_code(code)!

		// av.disassemble('${code}', acl.fun.chunk)

		asserts.call_and_run(mut av, acl, facts) or {
			av.disassemble('${code}', acl.fun.chunk)
			dump(acl.fun.chunk.code)
			return err
		}
		assert av.stack_last_popped() == m.make_value(true)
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

fn test_chunk_state_of_assert_with_less_than() {
	code := 'assert 1 < 2'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 13

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0010
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.lt)]
	// 0011
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.assert)]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_assert_with_greater_than() {
	code := 'assert 1 > 2'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 13

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0010
	assert acl.fun.chunk.code[offset + 10..offset + 11] == [u8(OpCode.gt)]
	// 0011
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.assert)]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts) or {
		assert err.msg().contains('assert failed')
		assert av.stack_last_popped() == m.make_value(false)
		assert av.stack_pop() == av.make_value(acl)
		assert av.stack_ip == 0
		return
	}
	assert false
}
