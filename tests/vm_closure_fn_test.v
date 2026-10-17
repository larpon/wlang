import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_for_2_anonymous_closures() ! {
	code := 'f :: fn(a int) { fn[a](b int) int { return a + b } }
f'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['closure', 'set_global', 'get_global', 'pop',
		'return']

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { return a + b }', bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code[0..3] == [u8(OpCode.get_local), 0, 0]
		assert bf.chunk.code[3..9] == [u8(OpCode.closure), 0, 0, 0, 0, 1]
		assert bf.chunk.code[9..12] == [u8(OpCode.set_local), 0, 1]
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== return a + b', cf.chunk)

			assert cf.chunk.code.len == 7

			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			assert cf.chunk.code[2..5] == [u8(OpCode.get_local), 0, 0]
			assert cf.chunk.code[5..6] == [u8(OpCode.add)]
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

	// av.disassemble('${@FN} ==\n== code ==\n${code}\n== /code', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['closure', 'set_global', 'get_global', 'pop',
		'return']

	bf := acl.fun.chunk.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n== fn[a](b int) int { fn[a,b](c int) int { return a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code[0..3] == [u8(OpCode.get_local), 0, 0]
		assert bf.chunk.code[3..9] == [u8(OpCode.closure), 0, 0, 0, 0, 1]
		assert bf.chunk.code[9..12] == [u8(OpCode.set_local), 0, 1]
		assert bf.chunk.code[12..13] == [u8(OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// av.disassemble('${@FN} ==\n== fn[a,b](c int) int { return a + b + c }', cf.chunk)

			assert cf.chunk.code.len == 15

			assert cf.chunk.code[0..2] == [u8(OpCode.get_free), 0]
			assert cf.chunk.code[2..5] == [u8(OpCode.get_local), 0, 0]
			assert cf.chunk.code[5..11] == [u8(OpCode.closure), 0, 0, 0, 0, 2]
			assert cf.chunk.code[11..14] == [u8(OpCode.set_local), 0, 1]
			assert cf.chunk.code[14..15] == [u8(OpCode.return)]

			df := cf.chunk.constants[0].as_fn()
			{
				// av.disassemble('${@FN} ==\n== return a + b + c', df.chunk)

				assert df.chunk.code.len == 10

				assert df.chunk.code[0..2] == [u8(OpCode.get_free), 0]
				assert df.chunk.code[2..4] == [u8(OpCode.get_free), 1]
				assert df.chunk.code[4..5] == [u8(OpCode.add)]
				assert df.chunk.code[5..8] == [u8(OpCode.get_local), 0, 0]
				assert df.chunk.code[8..9] == [u8(OpCode.add)]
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

	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	assert acl.fun.chunk.code[offset + 8..offset + 14] == [u8(OpCode.closure), 0, 0, 0,
		u8(const_offset + 1), 0]
	assert acl.fun.chunk.code[offset + 14..offset + 17] == [u8(OpCode.set_global), 0, base + 1]
	assert acl.fun.chunk.code[offset + 17..offset + 20] == [u8(OpCode.get_global), 0, base + 1]
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.pop)]
	assert acl.fun.chunk.code[offset + 21..offset + 22] == [u8(OpCode.return)]

	bf := acl.fun.chunk.constants[const_offset + 1].as_fn()
	{
		// av.disassemble('${@FN} ==\n== fn() { a :: 66; fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }', bf.chunk)

		assert bf.chunk.code.len == 21

		assert bf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
		assert bf.chunk.code[8..11] == [u8(OpCode.get_local), 0, 0]
		assert bf.chunk.code[11..17] == [u8(OpCode.closure), 0, 0, 0, 1, 1]
		assert bf.chunk.code[17..20] == [u8(OpCode.set_local), 0, 1]
		assert bf.chunk.code[20..21] == [u8(OpCode.return)]

		cf := bf.chunk.constants[1].as_fn()
		{
			// av.disassemble('${@FN} ==\n== fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }', cf.chunk)

			assert cf.chunk.code.len == 23

			assert cf.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
			assert cf.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
			assert cf.chunk.code[8..10] == [u8(OpCode.get_free), 0]
			assert cf.chunk.code[10..13] == [u8(OpCode.get_local), 0, 0]
			assert cf.chunk.code[13..19] == [u8(OpCode.closure), 0, 0, 0, 1, 2]
			assert cf.chunk.code[19..22] == [u8(OpCode.set_local), 0, 1]
			assert cf.chunk.code[22..23] == [u8(OpCode.return)]

			df := cf.chunk.constants[1].as_fn()
			{
				// av.disassemble('${@FN} ==\n== fn[a,b]() int { c :: 88; return glbl + a + b + c } }', df.chunk)

				assert df.chunk.code.len == 22

				assert df.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
				assert df.chunk.code[5..8] == [u8(OpCode.set_local), 0, 0]
				assert df.chunk.code[8..11] == [u8(OpCode.get_global), 0, base]
				assert df.chunk.code[11..13] == [u8(OpCode.get_free), 0]
				assert df.chunk.code[13..14] == [u8(OpCode.add)]
				assert df.chunk.code[14..16] == [u8(OpCode.get_free), 1]
				assert df.chunk.code[16..17] == [u8(OpCode.add)]
				assert df.chunk.code[17..20] == [u8(OpCode.get_local), 0, 0]
				assert df.chunk.code[20..21] == [u8(OpCode.add)]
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
