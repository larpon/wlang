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
	code := 'f :: fn(a int) { fn[a](b int) int { return a + b } }
f'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 14

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, base]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { return a + b }', bf.chunk)

		assert bf.chunk.code.len == 13

		// 0000
		assert bf.chunk.code[0..3] == [u8(OpCode.get_local), 0, 0]
		// 0003
		assert bf.chunk.code[3..9] == [u8(OpCode.closure), 0, 0, 0, 0, 1]
		// 0009
		assert bf.chunk.code[9..12] == [u8(OpCode.set_local), 0, 1]
		// 0012
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== return a + b', cf.chunk)

			assert cf.chunk.code.len == 7

			// 0000
			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			// 0002
			assert cf.chunk.code[2..5] == [u8(OpCode.get_local), 0, 0]
			// 0005
			assert cf.chunk.code[5..6] == [u8(OpCode.add)]
			// 0006
			assert cf.chunk.code[6..7] == [u8(OpCode.return_value)]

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
	code := 'f :: fn(a int) {
    fn[a](b int) {
      fn[a,b](c int) int {
        return a + b + c
      }
    }
  }
f'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 14

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, base]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.pop)]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 14] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { fn[a,b](c int) int { return a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 13

		// 0000
		assert bf.chunk.code[0..3] == [u8(OpCode.get_local), 0, 0]
		// 0003
		assert bf.chunk.code[3..9] == [u8(OpCode.closure), 0, 0, 0, 0, 1]
		// 0009
		assert bf.chunk.code[9..12] == [u8(OpCode.set_local), 0, 1]
		// 0012
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== fn[a,b](c int) int { return a + b + c }', cf.chunk)

			assert cf.chunk.code.len == 15

			// 0000
			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			// 0002
			assert cf.chunk.code[2..5] == [u8(OpCode.get_local), 0, 0]
			// 0005
			assert cf.chunk.code[5..11] == [u8(OpCode.closure), 0, 0, 0, 0, 2]
			// 0011
			assert cf.chunk.code[11..14] == [u8(OpCode.set_local), 0, 1]
			// 0014
			assert cf.chunk.code[14..15] == [u8(OpCode.return)]

			df := cf.chunk.constants[0].as_fn()
			{
				// av.disassemble('${@FN} ==\n== return a + b + c', df.chunk)

				assert df.chunk.code.len == 10

				// 0000
				assert df.chunk.code[0..2] == [u8(OpCode.get_free), 0]
				// 0002
				assert df.chunk.code[2..4] == [u8(OpCode.get_free), 1]
				// 0004
				assert df.chunk.code[4..5] == [u8(OpCode.add)]
				// 0005
				assert df.chunk.code[5..8] == [u8(OpCode.get_local), 0, 0]
				// 0008
				assert df.chunk.code[8..9] == [u8(OpCode.add)]
				// 0009
				assert df.chunk.code[9..10] == [u8(OpCode.return_value)]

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
f :: fn() {
  a :: 66
  fn[a]() {
    b :: 77
    fn[a,b]() int {
      c :: 88
      return glbl + a + b + c
    }
  }
}
f'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 22

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 14] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 1), 0]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 17] == [u8(OpCode.set_global), 0, base + 1]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 20] == [u8(OpCode.get_global), 0, base + 1]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.pop)]
	// 0021
	assert acl.fun.chunk.code[offset + 21..offset + 22] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 1].as_fn()
	{
		// av.disassemble('${@FN} ==\n== fn() { a :: 66; fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 21

		// 0000
		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0005
		assert bf.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
		// 0008
		assert bf.chunk.code[8..11] == [u8(OpCode.get_local), 0, 0]
		// 0011
		assert bf.chunk.code[11..17] == [u8(OpCode.closure), 0, 0, 0, 1, 1]
		// 0017
		assert bf.chunk.code[17..20] == [u8(OpCode.set_local), 0, 1]
		// 0020
		assert bf.chunk.code[20..21] == [u8(OpCode.return)]

		cf := bf.chunk.constants[1].as_fn()
		{
			// av.disassemble('${@FN} ==\n== fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }', cf.chunk)

			assert cf.chunk.code.len == 23

			// 0000
			assert cf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
			// 0005
			assert cf.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
			// 0008
			assert cf.chunk.code[8..10] == [u8(OpCode.get_free), 0]
			// 0010
			assert cf.chunk.code[10..13] == [u8(OpCode.get_local), 0, 0]
			// 0013
			assert cf.chunk.code[13..19] == [u8(OpCode.closure), 0, 0, 0, 1, 2]
			// 0019
			assert cf.chunk.code[19..22] == [u8(OpCode.set_local), 0, 1]
			// 0022
			assert cf.chunk.code[22..23] == [u8(OpCode.return)]

			df := cf.chunk.constants[1].as_fn()
			{
				// av.disassemble('${@FN} ==\n== fn[a,b]() int { c :: 88; return glbl + a + b + c } }', df.chunk)

				assert df.chunk.code.len == 22

				// 0000
				assert df.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
				// 0005
				assert df.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
				// 0008
				assert df.chunk.code[8..11] == [u8(OpCode.get_global), 0, base]
				// 0011
				assert df.chunk.code[11..13] == [u8(OpCode.get_free), 0]
				// 0013
				assert df.chunk.code[13..14] == [u8(OpCode.add)]
				// 0014
				assert df.chunk.code[14..16] == [u8(OpCode.get_free), 1]
				// 0016
				assert df.chunk.code[16..17] == [u8(OpCode.add)]
				// 0017
				assert df.chunk.code[17..20] == [u8(OpCode.get_local), 0, 0]
				// 0020
				assert df.chunk.code[20..21] == [u8(OpCode.add)]
				// 0021
				assert df.chunk.code[21..22] == [u8(OpCode.return_value)]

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
