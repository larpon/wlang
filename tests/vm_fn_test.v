import w.vm { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_function_declarations() {
	test_value_case_0_fn := asserts.compile_code_to_vm_closure('', 'a')!
	code_and_result := {
		'fn a(){}': Value(test_value_case_0_fn)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_short_decl_function_with_body_with_return() {
	code := 'fn a() int { return 5 + 10 }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 6

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== return 5 + 10', bf.chunk)

		assert bf.chunk.code.len == 6

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..4] == [u8(OpCode.constant), 1]
		// 0004
		assert bf.chunk.code[4..5] == [u8(OpCode.add)]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(5)
		assert bf.chunk.constants[1] == Value(10)
	}

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('a')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_body() {
	code := 'fn a() { 5 + 10 }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 6

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== 5 + 10', bf.chunk)

		assert bf.chunk.code.len == 7

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..4] == [u8(OpCode.constant), 1]
		// 0004
		assert bf.chunk.code[4..5] == [u8(OpCode.add)]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert bf.chunk.code[6..7] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(5)
		assert bf.chunk.constants[1] == Value(10)
	}

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('a')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_multi_stmt_body() {
	code := 'fn a() { 1; 2 }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 6

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== 1; 2', bf.chunk)

		assert bf.chunk.code.len == 7

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.pop)]
		// 0003
		assert bf.chunk.code[3..5] == [u8(OpCode.constant), 1]
		// 0005
		assert bf.chunk.code[5..6] == [u8(OpCode.pop)]
		// 0006
		assert bf.chunk.code[6..7] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(1)
		assert bf.chunk.constants[1] == Value(2)
	}

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('a')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_short_decl_function_with_empty_body() {
	code := 'fn a() {}'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 6

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== <empty func>', bf.chunk)

		assert bf.chunk.code.len == 1
		// 0001
		assert bf.chunk.code[0..1] == [u8(OpCode.return)]
	}

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('a')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
