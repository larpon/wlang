import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

const small_rescursive_program_01 = '
count_down :: fn(x int) int {
  if x == 0 {
    return 0
  } else {
    return count_down(x - 1)
  }
}
count_down(1)'

const small_rescursive_program_02 = '
count_down :: fn(x int) int {
  if x == 0 {
    return 0
  } else {
    return count_down(x - 1)
  }
}
wrapper :: fn() int {
  return count_down(1)
};
wrapper()'

const small_rescursive_program_03 = '
wrapper :: fn() int {
  count_down :: fn(x int) int {
    if x == 0 {
      return 0
    } else {
      return count_down(x - 1)
    }
  }
  return count_down(1)
}
wrapper()'

fn test_last_popped_values_of_small_programs() {
	code_and_result := {
		small_rescursive_program_01: m.make_value(0)
		small_rescursive_program_02: m.make_value(0)
		small_rescursive_program_03: m.make_value(0)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_for_recursive_closure() ! {
	code := 'count_down :: fn(x int) int { return count_down(x - 1) }; count_down(1)'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 21

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, base]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 17] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 19] == [u8(OpCode.call), 1]
	// 0019
	assert acl.fun.chunk.code[offset + 19..offset + 20] == [u8(OpCode.pop)]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== return count_down(x - 1)', bf.chunk)

		assert bf.chunk.code.len == 13

		// 0000
		assert bf.chunk.code[0..1] == [u8(OpCode.current_closure)]
		// 0001
		assert bf.chunk.code[1..4] == [u8(OpCode.get_local), 0, 0]
		// 0004
		assert bf.chunk.code[4..9] == [u8(OpCode.constant), 0, 0, 0, 0]
		// 0009
		assert bf.chunk.code[9..10] == [u8(OpCode.subtract)]
		// 0010
		assert bf.chunk.code[10..12] == [u8(OpCode.call), 1]
		// 0012
		assert bf.chunk.code[12..13] == [u8(OpCode.return_value)]

		assert bf.chunk.constants.len == 1
	}

	assert acl.fun.chunk.constants.len == const_offset + 2

	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(1)

	// NOTE: Program is an infinite loop so we do not run it:
	// asserts.call_and_run(mut av, acl, facts)!
}

fn test_chunk_state_for_wrapped_recursive_closure() ! {
	code := '
wrapper :: fn() int {
  count_down :: fn(x int) int {
    return count_down(x - 1)
  }
  return count_down(1)
}
wrapper()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 16

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 6] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 0), 0]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0, base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 12] == [u8(OpCode.get_global), 0, base]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 14] == [u8(OpCode.call), 0]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 15] == [u8(OpCode.pop)]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 16] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n==\ncount_down :: fn(x int) int {\n  return count_down(x - 1)\n}\ncount_down(1)',
		// 	bf.chunk)

		assert bf.chunk.code.len == 20

		// 0000
		assert bf.chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
		// 0006
		assert bf.chunk.code[6..9] == [u8(OpCode.set_local), 0, 0]
		// 0009
		assert bf.chunk.code[9..12] == [u8(OpCode.get_local), 0, 0]
		// 0012
		assert bf.chunk.code[12..17] == [u8(OpCode.constant), 0, 0, 0, 1]
		// 0017
		assert bf.chunk.code[17..19] == [u8(OpCode.call), 1]
		// 0019
		assert bf.chunk.code[19..20] == [u8(OpCode.return_value)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== return count_down(x - 1)', cf.chunk)

			assert cf.chunk.code.len == 13

			// 0000
			assert cf.chunk.code[0..1] == [u8(OpCode.current_closure)]
			// 0001
			assert cf.chunk.code[1..4] == [u8(OpCode.get_local), 0, 0]
			// 0004
			assert cf.chunk.code[4..9] == [u8(OpCode.constant), 0, 0, 0, 0]
			// 0009
			assert cf.chunk.code[9..10] == [u8(OpCode.subtract)]
			// 0010
			assert cf.chunk.code[10..12] == [u8(OpCode.call), 1]
			// 0012
			assert cf.chunk.code[12..13] == [u8(OpCode.return_value)]

			assert cf.chunk.constants.len == 1
		}

		assert bf.chunk.constants.len == 2
	}

	assert acl.fun.chunk.constants.len == const_offset + 1

	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	// NOTE: Program is an infinite loop so we do not run it:
	// asserts.call_and_run(mut av, acl, facts)!
}
