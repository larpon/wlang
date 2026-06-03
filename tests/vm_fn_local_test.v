import w.bytecode { Closure, OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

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

	// TODO: this should result in an error:
	// program_3 := 'global_seed :: 50
	// minus_one :: fn() int {
	//   num := 0
	//   global_seed = 0 // <- this is not giving an error
	//   { num = num + 1 }
	//   return global_seed - num
	// }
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
		program_1:                                     m.make_value(97)
		program_2:                                     m.make_value(97)
		// program_3: m.make_value(97)
		// TODO: this is shadowing the function itself: 'one :: fn() int { one := 1; return one }; one()': m.make_value(1)
		// TODO: this is shadowing the function itself: 'fn one() int { one := 1; return one }; one()':    m.make_value(1)
		'one :: fn() int { x := 1; return x }; one()': m.make_value(1)
		'fn one() int { x := 1; return x }; one()':    m.make_value(1)
		program_4:                                     m.make_value(3)
		program_5:                                     m.make_value(10)
		program_6:                                     m.make_value(150)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_local_variable_scope_1() {
	code := 'num :: 55; fn n() { num }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 7] == [u8(OpCode.set_global), asserts.c_user_globals_base]
	// 0007
	assert acl.fun.chunk.code[offset + 7..offset + 13] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 1), 0]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 15] == [u8(OpCode.set_global),
		asserts.c_user_globals_base + 1]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 1].as_fn()
	{
		// av.disassemble('${@FN} ==\n== num', bf.chunk)

		assert bf.chunk.code.len == 4

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_global), asserts.c_user_globals_base]
		// 0002
		assert bf.chunk.code[2..3] == [u8(OpCode.pop)]
		// 0003
		assert bf.chunk.code[3..4] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(55)
	assert acl.fun.chunk.constants[const_offset + 1].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_2() {
	code := 'fn n() { num := 55; num }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 9

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 8] == [u8(OpCode.set_global), asserts.c_user_globals_base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== num := 55; num', bf.chunk)

		assert bf.chunk.code.len == 11

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..7] == [u8(OpCode.set_local), 0]
		// 0007
		assert bf.chunk.code[7..9] == [u8(OpCode.get_local), 0]
		// 0009
		assert bf.chunk.code[9..10] == [u8(OpCode.pop)]
		// 0010
		assert bf.chunk.code[10..11] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == m.make_value(55)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_3() {
	code := 'fn n() { a := 55; b := 77; a + b }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 9

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 8] == [u8(OpCode.set_global), asserts.c_user_globals_base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 9] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== num := 55; num', bf.chunk)

		assert bf.chunk.code.len == 21

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..7] == [u8(OpCode.set_local), 0]
		// 0007
		assert bf.chunk.code[7..12] == [u8(OpCode.constant), 0, 0, 0, 1]
		// 0012
		assert bf.chunk.code[12..14] == [u8(OpCode.set_local), 1]
		// 0014
		assert bf.chunk.code[14..16] == [u8(OpCode.get_local), 0]
		// 0016
		assert bf.chunk.code[16..18] == [u8(OpCode.get_local), 1]
		// 0018
		assert bf.chunk.code[18..19] == [u8(OpCode.add)]
		// 0019
		assert bf.chunk.code[19..20] == [u8(OpCode.pop)]
		// 0020
		assert bf.chunk.code[20..21] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == m.make_value(55)
		assert bf.chunk.constants[1] == m.make_value(77)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Closure{
		fun: bf
	})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
