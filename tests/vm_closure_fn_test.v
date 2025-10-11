import w.vm { OpCode, Value }
import w.asserts

const small_program_01 = '// GOAL 1
new_adder :: fn(a int) fn(int) int {
  adder :: fn[a](b int) int { return a + b }
  return adder
}
add_two :: new_adder(2)
add_two(3)'

const small_program_02 = '// P 2
o :: fn(a int) int {
  f :: fn[a](b int) int {
    return a + b
  }
  return f(2)
}
o(1)'

const small_program_03 = '// P 3
new_closure :: fn(a int) fn()int {
  return fn[a]() { return a }
}
closure :: new_closure(99)
closure()'

const small_program_04 = '// P 4
new_adder :: fn(a int, b int) fn(int) int {
  return fn[a,b] v(c int) int { return a + b + c }
}
adder :: new_adder(1, 2)
adder(8)'

const small_program_05 = '// P 5
fn(a int) fn(int)fn(int)int {
  return fn[a](b int) fn(int)int {
    return fn[a,b](c int) int {
      return a + b + c
    }
  }
}(1)(2)(3)'

const small_program_06 = '// P 6
new_adder_outer :: fn(a int, b int) fn(int)fn(int)int {
  c :: a + b
  return fn[c](d int) fn(int) int {
    e :: d + c
    return fn[e](f int) { return e + f }
  }
}
new_adder_inner :: new_adder_outer(1, 2)
adder :: new_adder_inner(3)
adder(8)'

const small_program_07 = '// GOAL 2
a :: 1
b :: 2

first_local :: fn() fn()int {
  c :: 3
  d :: 4
  v :: a + b + c + d
  second_local :: fn[c,d]() int {
    e :: 5
    f :: 6
    return a + b + c + d + e + f
  }
  return second_local
}
first_local()()'

const small_program_08 = '// P 8
new_adder :: fn(a int, b int) fn(int)int {
  c :: a + b
  return fn[c](d int) { return c + d }
}
adder :: new_adder(1, 2)
adder(8)'

const small_program_09 = '// P 9
new_adder_outer :: fn(a int, b int) fn(int)fn(int)int {
  c :: a + b
  return fn[c](d int) fn(int)int {
    e :: d + c
    return fn[e](f int) { return e + f }
  }
}
new_adder_inner :: new_adder_outer(1, 2)
adder :: new_adder_inner(3)
adder(8)'

const small_program_10 = '// P 10
a :: 1
new_adder_outer :: fn(b int) fn(int)fn(int)int {
  return fn[b](c int) fn(int)int {
    return fn[b,c](d int) int { return a + b + c + d }
  }
}
new_adder_inner :: new_adder_outer(2)
adder :: new_adder_inner(3)
adder(8)'

const small_program_11 = '// P 11
new_closure :: fn(a int, b int) fn()int {
  one :: fn[a]() int { return a }
  two :: fn[b]() int { return b }
  return fn[one,two]() int { return one() + two() }
}
closure :: new_closure(9, 90)
closure()'

fn test_last_popped_values_of_small_programs() {
	code_and_result := {
		small_program_01: Value(5)
		small_program_02: Value(3)
		small_program_03: Value(99)
		small_program_04: Value(11)
		small_program_05: Value(6)
		small_program_06: Value(14)
		small_program_07: Value(21)
		small_program_08: Value(11)
		small_program_09: Value(14)
		small_program_10: Value(14)
		small_program_11: Value(99)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

/*
input: `
fn(a) {
  fn(b) {
    a + b
  }
}
`,
expectedConstants: []interface{}{
  []code.Instructions{
    code.Make(code.OpGetFree, 0),
    code.Make(code.OpGetLocal, 0),
    code.Make(code.OpAdd),
    code.Make(code.OpReturnValue),
  },
  []code.Instructions{
    code.Make(code.OpGetLocal, 0),
    code.Make(code.OpClosure, 0, 1),
    code.Make(code.OpReturnValue),
  },
},
expectedInstructions: []code.Instructions{
  code.Make(code.OpClosure, 1, 0),
  code.Make(code.OpPop),
},
*/

fn test_chunk_state_for_2_anonymous_closures() ! {
	code := 'fn(a int) { fn[a](b int) int { return a + b } }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 6

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 0]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { return a + b }', bf.chunk)

		assert bf.chunk.code.len == 8

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..5] == [u8(OpCode.closure), 0, 1]
		// 0005
		assert bf.chunk.code[5..7] == [u8(OpCode.set_local), 1]
		// 0007
		assert bf.chunk.code[7..8] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0] as vm.Fn
		{
			// av.disassemble('${@FN} ==\n== return a + b', cf.chunk)

			assert cf.chunk.code.len == 6

			// 0000
			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			// 0002
			assert cf.chunk.code[2..4] == [u8(OpCode.get_local), 0]
			// 0004
			assert cf.chunk.code[4..5] == [u8(OpCode.add)]
			// 0005
			assert cf.chunk.code[5..6] == [u8(OpCode.return_value)]

			assert cf.chunk.constants.len == 0
		}

		assert bf.chunk.constants.len == 1
	}

	assert acl.fun.chunk.constants.len == 1

	assert acl.fun.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

/*
{
  input: `
  fn(a) {
    fn(b) {
      fn(c) {
        a + b + c
      }
    }
  };
  `,
  expectedInstructions: []code.Instructions{
    code.Make(code.OpClosure, 2, 0),
    code.Make(code.OpPop),
  },
  expectedConstants: []interface{}{
    []code.Instructions{
      code.Make(code.OpGetLocal, 0),
      code.Make(code.OpClosure, 1, 1),
      code.Make(code.OpReturnValue),
    },
    []code.Instructions{
      code.Make(code.OpGetFree, 0),
      code.Make(code.OpGetLocal, 0),
      code.Make(code.OpClosure, 0, 2),
      code.Make(code.OpReturnValue),
    },
    []code.Instructions{
      code.Make(code.OpGetFree, 0),
      code.Make(code.OpGetFree, 1),
      code.Make(code.OpAdd),
      code.Make(code.OpGetLocal, 0),
      code.Make(code.OpAdd),
      code.Make(code.OpReturnValue),
    },
  },
},
*/

fn test_chunk_state_3_anonymous_closures() {
	code := 'fn(a int) {
    fn[a](b int) {
      fn[a,b](c int) int {
        return a + b + c
      }
    }
  }'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 6

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 0]
	// 0005
	assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[0] as vm.Fn
	{
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { fn[a,b](c int) int { return a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 8

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..5] == [u8(OpCode.closure), 0, 1]
		// 0005
		assert bf.chunk.code[5..7] == [u8(OpCode.set_local), 1]
		// 0007
		assert bf.chunk.code[7..8] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0] as vm.Fn
		{
			// av.disassemble('${@FN} ==\n== fn[a,b](c int) int { return a + b + c }', cf.chunk)

			assert cf.chunk.code.len == 10

			// 0000
			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			// 0002
			assert cf.chunk.code[2..4] == [u8(OpCode.get_local), 0]
			// 0004
			assert cf.chunk.code[4..7] == [u8(OpCode.closure), 0, 2]
			// 0007
			assert cf.chunk.code[7..9] == [u8(OpCode.set_local), 1]
			// 0009
			assert cf.chunk.code[9..10] == [u8(OpCode.return)]

			df := cf.chunk.constants[0] as vm.Fn
			{
				// av.disassemble('${@FN} ==\n== return a + b + c', df.chunk)

				assert df.chunk.code.len == 9

				// 0000
				assert df.chunk.code[0..2] == [u8(OpCode.get_free), 0]
				// 0002
				assert df.chunk.code[2..4] == [u8(OpCode.get_free), 1]
				// 0004
				assert df.chunk.code[4..5] == [u8(OpCode.add)]
				// 0005
				assert df.chunk.code[5..7] == [u8(OpCode.get_local), 0]
				// 0007
				assert df.chunk.code[7..8] == [u8(OpCode.add)]
				// 0008
				assert df.chunk.code[8..9] == [u8(OpCode.return_value)]

				assert df.chunk.constants.len == 0
			}

			assert cf.chunk.constants.len == 1
		}

		assert bf.chunk.constants.len == 1
	}

	assert acl.fun.chunk.constants.len == 1

	assert acl.fun.chunk.constants[0] as vm.Fn == bf

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

/* TODO: also add this
{
  input: `
  let global = 55;
  fn() {
    let a = 66;
    fn() {
      let b = 77;
      fn() {
        let c = 88;
        global + a + b + c;
      }
    }
  }
  `,
  expectedConstants: []interface{}{
    55,
    66,
    77,
    88,
    []code.Instructions{
      code.Make(code.OpConstant, 3),
      code.Make(code.OpSetLocal, 0),
      code.Make(code.OpGetGlobal, 0),
      code.Make(code.OpGetFree, 0),
      code.Make(code.OpAdd),
      code.Make(code.OpGetFree, 1),
      code.Make(code.OpAdd),
      code.Make(code.OpGetLocal, 0),
      code.Make(code.OpAdd),
      code.Make(code.OpReturnValue),
    },
    []code.Instructions{
      code.Make(code.OpConstant, 2),
      code.Make(code.OpSetLocal, 0),
      code.Make(code.OpGetFree, 0),
      code.Make(code.OpGetLocal, 0),
      code.Make(code.OpClosure, 4, 2),
      code.Make(code.OpReturnValue),
    },
    []code.Instructions{
      code.Make(code.OpConstant, 1),
      code.Make(code.OpSetLocal, 0),
      code.Make(code.OpGetLocal, 0),
      code.Make(code.OpClosure, 5, 1),
      code.Make(code.OpReturnValue),
    },
  },
  expectedInstructions: []code.Instructions{
    code.Make(code.OpConstant, 0),
    code.Make(code.OpSetGlobal, 0),
    code.Make(code.OpClosure, 6, 0),
    code.Make(code.OpPop),
  },
},
*/
// fn test_chunk_state_4_anonymous_closures() {
//   code := 'global :: 55
// fn() {
//   a :: 66
//   fn[a]() {
//     b :: 77
//     fn[a,b]() int {
//       c :: 88
//       return global + a + b + c
//     }
//   }
// }'
// 	mut av, acl, acf := asserts.compile_code(code)!
//
// 	av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)
//
// 	// assert acl.fun.chunk.code.len == 6
// 	//
// 	// // 0000
// 	// assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
// 	// // 0003
// 	// assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 1]
// 	// // 0005
// 	// assert acl.fun.chunk.code[5..6] == [u8(OpCode.return)]
//
// 	bf := acl.fun.chunk.constants[2] as vm.Fn
// 	{
// 		av.disassemble('${@FN} ==\n== fn[a](b int) int { fn[a,b](c int) int { return a + b + c } }', bf.chunk)
//
// 		// assert bf.chunk.code.len == 6
// 		//
// 		// // 0000
// 		// assert bf.chunk.code[0..3] == [u8(OpCode.closure), 0, 1]
// 		// // 0003
// 		// assert bf.chunk.code[3..5] == [u8(OpCode.set_local), 1]
// 		// // 0005
// 		// assert bf.chunk.code[5..6] == [u8(OpCode.return)]
//
// 		cf := bf.chunk.constants[3] as vm.Fn
// 		{
// 			av.disassemble('${@FN} ==\n== fn[a,b](c int) int { return a + b + c }', cf.chunk)
//
// 			// assert cf.chunk.code.len == 6
// 			//
// 			// // 0000
// 			// assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
// 			// // 0002
// 			// assert cf.chunk.code[2..4] == [u8(OpCode.get_local), 1]
// 			// // 0004
// 			// assert cf.chunk.code[4..5] == [u8(OpCode.add)]
// 			// // 0005
// 			// assert cf.chunk.code[5..6] == [u8(OpCode.return_value)]
//
// 		df := cf.chunk.constants[3] as vm.Fn
// 		{
// 			av.disassemble('${@FN} ==\n== return a + b + c', df.chunk)
//
// 			// assert cf.chunk.code.len == 6
// 			//
// 			// // 0000
// 			// assert df.chunk.code[0..2] == [u8(OpCode.get_free), 0]
// 			// // 0002
// 			// assert df.chunk.code[2..4] == [u8(OpCode.get_local), 1]
// 			// // 0004
// 			// assert df.chunk.code[4..5] == [u8(OpCode.add)]
// 			// // 0005
// 			// assert df.chunk.code[5..6] == [u8(OpCode.return_value)]
// 			//
// 			// assert df.chunk.constants.len == 0
// 		}
//
//
// 			// assert cf.chunk.constants.len == 0
// 		}
//
// 		// assert bf.chunk.constants.len == 2
// 	}
// 	// assert acl.fun.chunk.constants.len == 2
// 	//
// 	// assert acl.fun.chunk.constants[0] as vm.Fn == bf
// 	// assert acl.fun.chunk.constants[1] == Value('anon_2')
// 	// assert acl.fun.chunk.constants[2] == Value(24)
//
// 	asserts.call_and_run(mut av, acl, acf)!
//   assert false
//
//   // TODO: add asserts here also
// 	// assert av.stack_pop() == Value(vm.Closure{
// 	// 	fun: bf
// 	// })
// 	// assert av.stack_pop() == Value(acl)
// 	// assert av.stack_ip == 0
// }
