import w.vm { OpCode, Value }
import w.asserts

fn test_last_popped_values_of_various_functions() {
	program_1 := 'global_seed :: 50
minus_one :: fn() int {
  num := 1
  return global_seed - num
}

minus_two :: fn() int {
  num := 2
  return global_seed - num
}
minus_one() + minus_two()'
	program_2 := 'global_seed :: 50
minus_one :: fn() int {
  num := 0
  { num = num + 1 }
  return global_seed - num
}

minus_two :: fn() int {
  num := 1
  { num = num + 1 }
  return global_seed - num
}
minus_one() + minus_two()'
	// 	program_3 := 'global_seed :: 50
	// minus_one :: fn() int {
	//   num := 0
	//   global_seed = 0 // TODO: BUG: this is not giving an error
	//   { num = num + 1 }
	//   return global_seed - num
	// }
	//
	// minus_two :: fn() int {
	//   num := 1
	//   { num = num + 1 }
	//   return global_seed - num
	// }
	// minus_one() + minus_two()'

	program_4 := 'one_and_two :: fn() int { one := 1; two := 2; return one + two }; one_and_two();'

	program_5 := 'one_and_two :: fn() int { one := 1; two := 2; return one + two };
three_and_four :: fn() int { three := 3; four :: 4; return three + four };
one_and_two() + three_and_four()'

	program_6 := 'first_foobar :: fn() int { foobar := 50; return foobar }
second_foobar :: fn() int { foobar :: 100; return foobar }
first_foobar() + second_foobar()'
	code_and_result := {
		program_1:                                         Value(97)
		program_2:                                         Value(97)
		// program_3: Value(97)
		'one :: fn() int { one := 1; return one }; one()': Value(1)
		'fn one() int { one := 1; return one }; one()':    Value(1)
		program_4:                                         Value(3)
		program_5:                                         Value(10)
		program_6:                                         Value(150)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_local_variable_scope_1() {
	code := 'num :: 55; fn n() { num }'
	mut av, acl, acf := asserts.compile_code(code)!

	av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 10

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.set_global), 1]
	// 0004
	assert acl.fun.chunk.code[4..7] == [u8(OpCode.closure), 2, 0]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.set_global), 3]
	// 0009
	assert acl.fun.chunk.code[9..10] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[2] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== num', bf.chunk)

		assert bf.chunk.code.len == 4

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_global), 0]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.pop)]
		// 0003
		assert bf.chunk.code[3..4] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == Value('num')
	}

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(55)
	assert acl.fun.chunk.constants[1] == Value('num')
	assert acl.fun.chunk.constants[2] as vm.Fn == bf
	assert acl.fun.chunk.constants[3] == Value('n')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_2() {
	code := 'fn n() { num := 55; num }'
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
		// av.disassemble('${@FN} ==\n== num := 55; num', bf.chunk)

		assert bf.chunk.code.len == 8

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..4] == [u8(OpCode.set_local), 1]
		// 0004
		assert bf.chunk.code[4..6] == [u8(OpCode.get_local), 1]
		// 0006
		assert bf.chunk.code[6..7] == [u8(OpCode.pop)]
		// 0007
		assert bf.chunk.code[7..8] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == Value(55)
		assert bf.chunk.constants[1] == Value('num')
	}

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('n')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_3() {
	code := 'fn n() { a := 55; b := 77; a + b }'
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
		// av.disassemble('${@FN} ==\n== num := 55; num', bf.chunk)

		assert bf.chunk.code.len == 15

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
		// 0002
		assert bf.chunk.code[2..4] == [u8(OpCode.set_local), 1]
		// 0004
		assert bf.chunk.code[4..6] == [u8(OpCode.constant), 2]
		// 0006
		assert bf.chunk.code[6..8] == [u8(OpCode.set_local), 3]
		// 0008
		assert bf.chunk.code[8..10] == [u8(OpCode.get_local), 1]
		// 0010
		assert bf.chunk.code[10..12] == [u8(OpCode.get_local), 3]
		// 0012
		assert bf.chunk.code[12..13] == [u8(OpCode.add)]
		// 0013
		assert bf.chunk.code[13..14] == [u8(OpCode.pop)]
		// 0014
		assert bf.chunk.code[14..15] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 4
		assert bf.chunk.constants[0] == Value(55)
		assert bf.chunk.constants[1] == Value('a')
		assert bf.chunk.constants[2] == Value(77)
		assert bf.chunk.constants[3] == Value('b')
	}

	assert acl.fun.chunk.constants.len == 2
	assert acl.fun.chunk.constants[0] as vm.Fn == bf
	assert acl.fun.chunk.constants[1] == Value('n')

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(vm.Closure{
		fun: bf
	})
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
