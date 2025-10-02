import w.vm { Value }
import w.asserts

fn test_vm_state() {
	// vm_t_1()!
	// vm_t_2()!
	// vm_t_3()!
	// vm_t_4()!
}

fn test_results() {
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

// fn vm_t_1() ! {
// 	code := 'fn a() int { return 5 + 10 }'
// 	mut av, af, ac := asserts.compile_code(code)!
//
// 	// av.disassemble('${@FN} ==\n== ${code}', af.chunk)
// 	// dump(af.chunk.code)
//
// 	assert af.chunk.code.len == 5
//
// 	// 0000
// 	assert af.chunk.code[0..2] == [u8(OpCode.constant), 0]
// 	// 0002
// 	assert af.chunk.code[2..4] == [u8(OpCode.set_global), 1]
// 	// 0004
// 	assert af.chunk.code[4..5] == [u8(OpCode.return)]
//
// 	mut bv, mut bf, bc := asserts.compile_code('return 5 + 10')!
// 	{
// 		bf.name = 'a' // TODO: FIXME: this is messy and a shoehorn...
//
// 		// bv.disassemble('${@FN} ==\n== ${bc.source}', bf.chunk)
// 		// dump(bf.chunk.code)
//
// 		assert bf.chunk.code.len == 6
//
// 		// 0000
// 		assert bf.chunk.code[0..2] == [u8(OpCode.constant), 0]
// 		// 0002
// 		assert bf.chunk.code[2..4] == [u8(OpCode.constant), 1]
// 		// 0004
// 		assert bf.chunk.code[4..5] == [u8(OpCode.add)]
// 		// 0005
// 		assert bf.chunk.code[5..6] == [u8(OpCode.return_value)]
//
// 		assert bf.chunk.constants.len == 2
// 		assert bf.chunk.constants[0] == Value(5)
// 		assert bf.chunk.constants[1] == Value(10)
// 	}
//
// 	assert af.chunk.constants.len == 2
// 	assert af.chunk.constants[0] as vm.Fn == bf
// 	assert af.chunk.constants[1] == Value('a')
//
// 	asserts.call_and_run(mut av, af, ac)!
//
// 	assert av.stack_last_popped() as vm.Fn == bf
// 	assert av.stack_pop() == Value(af)
// 	assert av.stack_ip == 0
// }
