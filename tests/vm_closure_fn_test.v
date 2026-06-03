import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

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
		small_program_01: m.make_value(5)
		small_program_02: m.make_value(3)
		small_program_03: m.make_value(99)
		small_program_04: m.make_value(11)
		small_program_05: m.make_value(6)
		small_program_06: m.make_value(14)
		small_program_07: m.make_value(21)
		small_program_08: m.make_value(11)
		small_program_09: m.make_value(14)
		small_program_10: m.make_value(14)
		small_program_11: m.make_value(99)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_for_2_anonymous_closures() ! {
	code := 'fn(a int) { fn[a](b int) int { return a + b } }'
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
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { return a + b }', bf.chunk)

		assert bf.chunk.code.len == 11

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..8] == [u8(OpCode.closure), 0, 0, 0, 0, 1]
		// 0008
		assert bf.chunk.code[8..10] == [u8(OpCode.set_local), 1]
		// 0010
		assert bf.chunk.code[10..11] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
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

	assert acl.fun.chunk.constants.len == const_offset + 1

	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_3_anonymous_closures() {
	code := 'fn(a int) {
    fn[a](b int) {
      fn[a,b](c int) int {
        return a + b + c
      }
    }
  }'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)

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
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { fn[a,b](c int) int { return a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 11

		// 0000
		assert bf.chunk.code[0..2] == [u8(OpCode.get_local), 0]
		// 0002
		assert bf.chunk.code[2..8] == [u8(OpCode.closure), 0, 0, 0, 0, 1]
		// 0008
		assert bf.chunk.code[8..10] == [u8(OpCode.set_local), 1]
		// 0010
		assert bf.chunk.code[10..11] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== fn[a,b](c int) int { return a + b + c }', cf.chunk)

			assert cf.chunk.code.len == 13

			// 0000
			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			// 0002
			assert cf.chunk.code[2..4] == [u8(OpCode.get_local), 0]
			// 0004
			assert cf.chunk.code[4..10] == [u8(OpCode.closure), 0, 0, 0, 0, 2]
			// 0010
			assert cf.chunk.code[10..12] == [u8(OpCode.set_local), 1]
			// 0012
			assert cf.chunk.code[12..13] == [u8(OpCode.return)]

			df := cf.chunk.constants[0].as_fn()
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

	assert acl.fun.chunk.constants.len == const_offset + 1

	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_4_anonymous_closures() {
	code := 'glbl :: 55
fn() {
  a :: 66
  fn[a]() {
    b :: 77
    fn[a,b]() int {
      c :: 88
      return glbl + a + b + c
    }
  }
}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)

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
		// av.disassemble('${@FN} ==\n== fn() { a :: 66; fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 18

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..7] == [u8(OpCode.set_local), 0]
		// 0007
		assert bf.chunk.code[7..9] == [u8(OpCode.get_local), 0]
		// 0009
		assert bf.chunk.code[9..15] == [u8(OpCode.closure), 0, 0, 0, 1, 1]
		// 0015
		assert bf.chunk.code[15..17] == [u8(OpCode.set_local), 1]
		// 0017
		assert bf.chunk.code[17..18] == [u8(OpCode.return)]

		cf := bf.chunk.constants[1].as_fn()
		{
			// av.disassemble('${@FN} ==\n== fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }', cf.chunk)

			assert cf.chunk.code.len == 20

			// 0000
			assert cf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
			// 0005
			assert cf.chunk.code[5..7] == [u8(OpCode.set_local), 0]
			// 0007
			assert cf.chunk.code[7..9] == [u8(OpCode.get_free), 0]
			// 0009
			assert cf.chunk.code[9..11] == [u8(OpCode.get_local), 0]
			// 0011
			assert cf.chunk.code[11..17] == [u8(OpCode.closure), 0, 0, 0, 1, 2]
			// 0017
			assert cf.chunk.code[17..19] == [u8(OpCode.set_local), 1]
			// 0019
			assert cf.chunk.code[19..20] == [u8(OpCode.return)]

			df := cf.chunk.constants[1].as_fn()
			{
				// av.disassemble('${@FN} ==\n== fn[a,b]() int { c :: 88; return glbl + a + b + c } }', df.chunk)

				assert cf.chunk.code.len == 20

				// 0000
				assert df.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
				// 0005
				assert df.chunk.code[5..7] == [u8(OpCode.set_local), 0]
				// 0007
				assert df.chunk.code[7..9] == [u8(OpCode.get_global), asserts.c_user_globals_base]
				// 0009
				assert df.chunk.code[9..11] == [u8(OpCode.get_free), 0]
				// 0011
				assert df.chunk.code[11..12] == [u8(OpCode.add)]
				// 0012
				assert df.chunk.code[12..14] == [u8(OpCode.get_free), 1]
				// 0014
				assert df.chunk.code[14..15] == [u8(OpCode.add)]
				// 0015
				assert df.chunk.code[15..17] == [u8(OpCode.get_local), 0]
				// 0017
				assert df.chunk.code[17..18] == [u8(OpCode.add)]
				// 0018
				assert df.chunk.code[18..19] == [u8(OpCode.return_value)]

				assert df.chunk.constants.len == 1
			}

			assert cf.chunk.constants.len == 2
		}

		assert bf.chunk.constants.len == 2
	}
	assert acl.fun.chunk.constants.len == const_offset + 2

	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(55)
	assert acl.fun.chunk.constants[const_offset + 1].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
