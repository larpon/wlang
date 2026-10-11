import w.bytecode { OpCode }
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
	code := 'num :: 55; fn n() { num }
n()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, 0) == ['constant', 'set_global', 'constant', 'set_global',
		'constant', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global',
		'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast',
		'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant',
		'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global',
		'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'closure', 'set_global',
		'closure', 'set_global', 'closure', 'set_global', 'closure', 'set_global', 'closure',
		'set_global', 'closure', 'set_global', 'closure', 'set_global', 'closure', 'set_global',
		'closure', 'set_global', 'builtin_end', 'get_context', 'zero', 'frame_addr', 'dup',
		'constant', 'store', 'dup', 'field', 'nil', 'store', 'dup', 'field', 'closure', 'call',
		'store', 'dup', 'field', 'closure', 'call', 'store', 'dup', 'field', 'closure', 'call',
		'store', 'load', 'store', 'context_init_end', 'constant', 'set_global', 'closure',
		'set_global', 'get_global', 'call', 'pop', 'return']

	bf := acl.fun.chunk.constants[const_offset + 1].as_fn()
	{
		// av.disassemble('${@FN} ==\n== num', bf.chunk)

		assert bf.chunk.code.len == 5

		assert bf.chunk.code[0..3] == [u8(OpCode.get_global), 0, base]
		assert bf.chunk.code[3..4] == [u8(OpCode.pop)]
		assert bf.chunk.code[4..5] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 0
	}

	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(55)
	assert acl.fun.chunk.constants[const_offset + 1].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	// `n()` returns nil, so the last popped value is nil
	assert av.stack_last_popped() == bytecode.c_nil_value
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_2() {
	code := 'fn n() { num := 55; num }
n()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, 0) == ['constant', 'set_global', 'constant', 'set_global',
		'constant', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global',
		'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast',
		'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant',
		'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global',
		'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'closure', 'set_global',
		'closure', 'set_global', 'closure', 'set_global', 'closure', 'set_global', 'closure',
		'set_global', 'closure', 'set_global', 'closure', 'set_global', 'closure', 'set_global',
		'closure', 'set_global', 'builtin_end', 'get_context', 'zero', 'frame_addr', 'dup',
		'constant', 'store', 'dup', 'field', 'nil', 'store', 'dup', 'field', 'closure', 'call',
		'store', 'dup', 'field', 'closure', 'call', 'store', 'dup', 'field', 'closure', 'call',
		'store', 'load', 'store', 'context_init_end', 'closure', 'set_global', 'get_global', 'call',
		'pop', 'return']

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== num := 55; num', bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
		assert bf.chunk.code[8..11] == [u8(OpCode.get_local), 0, 0]
		assert bf.chunk.code[11..12] == [u8(OpCode.pop)]
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 1
		assert bf.chunk.constants[0] == m.make_value(55)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	// `n()` returns nil, so the last popped value is nil
	assert av.stack_last_popped() == bytecode.c_nil_value
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_local_variable_scope_3() {
	code := 'fn n() { a := 55; b := 77; a + b }
n()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, 0) == ['constant', 'set_global', 'constant', 'set_global',
		'constant', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global',
		'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast',
		'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant',
		'cast', 'set_global', 'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global',
		'constant', 'cast', 'set_global', 'constant', 'cast', 'set_global', 'closure', 'set_global',
		'closure', 'set_global', 'closure', 'set_global', 'closure', 'set_global', 'closure',
		'set_global', 'closure', 'set_global', 'closure', 'set_global', 'closure', 'set_global',
		'closure', 'set_global', 'builtin_end', 'get_context', 'zero', 'frame_addr', 'dup',
		'constant', 'store', 'dup', 'field', 'nil', 'store', 'dup', 'field', 'closure', 'call',
		'store', 'dup', 'field', 'closure', 'call', 'store', 'dup', 'field', 'closure', 'call',
		'store', 'load', 'store', 'context_init_end', 'closure', 'set_global', 'get_global', 'call',
		'pop', 'return']

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== a := 55; b := 77; a + b', bf.chunk)

		assert bf.chunk.code.len == 25

		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
		assert bf.chunk.code[8..13] == [u8(OpCode.constant), 0, 0, 0, 1]
		assert bf.chunk.code[13..16] == [u8(OpCode.set_local), 0, 1]
		assert bf.chunk.code[16..19] == [u8(OpCode.get_local), 0, 0]
		assert bf.chunk.code[19..22] == [u8(OpCode.get_local), 0, 1]
		assert bf.chunk.code[22..23] == [u8(OpCode.add)]
		assert bf.chunk.code[23..24] == [u8(OpCode.pop)]
		assert bf.chunk.code[24..25] == [u8(OpCode.return)]

		assert bf.chunk.constants.len == 2
		assert bf.chunk.constants[0] == m.make_value(55)
		assert bf.chunk.constants[1] == m.make_value(77)
	}

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0].as_fn() == bf

	asserts.call_and_run(mut av, acl, facts)!

	// `n()` returns nil, so the last popped value is nil
	assert av.stack_last_popped() == bytecode.c_nil_value
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_assign_to_global_const_in_fn_is_rejected() {
	program := 'global_seed :: 50
minus_one :: fn() int {
  num := 0
  global_seed = 0
  { num = num + 1 }
  return global_seed - num
}
minus_one()'
	cases := {
		program: asserts.ErrorMatch{
			error:   '<memory>:4:15: error: cannot assign to constant `global_seed` (declared with `::`)
  num := 0
  global_seed = 0
              ~'
			pass_at: 80
		}
	}
	asserts.expect_errors(cases)!
}
