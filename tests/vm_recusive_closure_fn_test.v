import w.bytecode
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

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['closure', 'set_global', 'get_global',
		'constant', 'call', 'pop', 'return']

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== return count_down(x - 1)', bf.chunk)

		assert asserts.op_names(bf.chunk, 0) == ['current_closure', 'get_local', 'constant',
			'subtract', 'call', 'return_value']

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

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n==\ncount_down :: fn(x int) int {\n  return count_down(x - 1)\n}\ncount_down(1)',
		// 	bf.chunk)

		assert asserts.op_names(bf.chunk, 0) == ['closure', 'set_local', 'get_local', 'constant',
			'call', 'return_value']

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== return count_down(x - 1)', cf.chunk)

			assert asserts.op_names(cf.chunk, 0) == ['current_closure', 'get_local', 'constant',
				'subtract', 'call', 'return_value']

			assert cf.chunk.constants.len == 1
		}

		assert bf.chunk.constants.len == 2
	}

	assert acl.fun.chunk.constants.len == const_offset + 1

	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	// NOTE: Program is an infinite loop so we do not run it:
	// asserts.call_and_run(mut av, acl, facts)!
}
