$test {
	backends: c, jit // TODO: too slow for the VM
}

$import mem
$import w.bytecode

$load './chunk_test_helpers.w'

c_arena_cap :: u64(64 * 1024 * 1024)

fn test_chunk_state_for_2_anonymous_closures() {
	code := 'f :: fn(a int) { fn[a](b int) int { return a + b } }
f'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_for_2_anonymous_closures ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_for_2_anonymous_closures ==\n== fn[a](b int) int { return a + b }'@temp, bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code.slice_view(0, 3) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(3, 9) == [u8(bytecode.OpCode.closure), 0, 0, 0, 0, 1]
		assert bf.chunk.code.slice_view(9, 12) == [u8(bytecode.OpCode.set_local), 0, 1]
		assert bf.chunk.code.slice_view(12, 13) == [u8(bytecode.OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// cpres.vm.disassemble('test_chunk_state_for_2_anonymous_closures ==\n== return a + b'@temp, cf.chunk)

			assert cf.chunk.code.len == 7

			assert cf.chunk.code.slice_view(0, 2) == [u8(bytecode.OpCode.get_free), 0]
			assert cf.chunk.code.slice_view(2, 5) == [u8(bytecode.OpCode.get_local), 0, 0]
			assert cf.chunk.code.slice_view(5, 6) == [u8(bytecode.OpCode.add)]
			assert cf.chunk.code.slice_view(6, 7) == [u8(bytecode.OpCode.return_value)]

			assert cf.chunk.constants.len == 0
		}

		assert bf.chunk.constants.len == 1
	}

	assert ch.constants.len == const_offset + 1

	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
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
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_3_anonymous_closures ==\n== code ==\n${code}\n== /code'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_3_anonymous_closures ==\n== fn[a](b int) int { fn[a,b](c int) int { return a + b + c } }'@temp, bf.chunk)

		assert bf.chunk.code.len == 13

		assert bf.chunk.code.slice_view(0, 3) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(3, 9) == [u8(bytecode.OpCode.closure), 0, 0, 0, 0, 1]
		assert bf.chunk.code.slice_view(9, 12) == [u8(bytecode.OpCode.set_local), 0, 1]
		assert bf.chunk.code.slice_view(12, 13) == [u8(bytecode.OpCode.return)]

		cf := bf.chunk.constants[0].as_fn()
		{
			// cpres.vm.disassemble('test_chunk_state_3_anonymous_closures ==\n== fn[a,b](c int) int { return a + b + c }'@temp, cf.chunk)

			assert cf.chunk.code.len == 15

			assert cf.chunk.code.slice_view(0, 2) == [u8(bytecode.OpCode.get_free), 0]
			assert cf.chunk.code.slice_view(2, 5) == [u8(bytecode.OpCode.get_local), 0, 0]
			assert cf.chunk.code.slice_view(5, 11) == [u8(bytecode.OpCode.closure), 0, 0, 0, 0, 2]
			assert cf.chunk.code.slice_view(11, 14) == [u8(bytecode.OpCode.set_local), 0, 1]
			assert cf.chunk.code.slice_view(14, 15) == [u8(bytecode.OpCode.return)]

			df := cf.chunk.constants[0].as_fn()
			{
				// cpres.vm.disassemble('test_chunk_state_3_anonymous_closures ==\n== return a + b + c'@temp, df.chunk)

				assert df.chunk.code.len == 10

				assert df.chunk.code.slice_view(0, 2) == [u8(bytecode.OpCode.get_free), 0]
				assert df.chunk.code.slice_view(2, 4) == [u8(bytecode.OpCode.get_free), 1]
				assert df.chunk.code.slice_view(4, 5) == [u8(bytecode.OpCode.add)]
				assert df.chunk.code.slice_view(5, 8) == [u8(bytecode.OpCode.get_local), 0, 0]
				assert df.chunk.code.slice_view(8, 9) == [u8(bytecode.OpCode.add)]
				assert df.chunk.code.slice_view(9, 10) == [u8(bytecode.OpCode.return_value)]

				assert df.chunk.constants.len == 0
			}

			assert cf.chunk.constants.len == 1
		}

		assert bf.chunk.constants.len == 1
	}

	assert ch.constants.len == const_offset + 1

	assert ch.constants[const_offset + 0].as_fn() == bf

	cpres.run()

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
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
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)
	base :: user_globals_offset(ch)

	// cpres.vm.disassemble('test_chunk_state_4_anonymous_closures ==\n== code ==\n${code}\n== /code'@temp, *ch)

	assert ch.code.len == offset + 22

	assert ch.code.slice_view(offset + 0, offset + 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	assert ch.code.slice_view(offset + 5, offset + 8) == [u8(bytecode.OpCode.set_global), 0, base]
	assert ch.code.slice_view(offset + 8, offset + 14) == [u8(bytecode.OpCode.closure), 0, 0, 0, u8(const_offset + 1), 0]
	assert ch.code.slice_view(offset + 14, offset + 17) == [u8(bytecode.OpCode.set_global), 0, base + 1]
	assert ch.code.slice_view(offset + 17, offset + 20) == [u8(bytecode.OpCode.get_global), 0, base + 1]
	assert ch.code.slice_view(offset + 20, offset + 21) == [u8(bytecode.OpCode.pop)]
	assert ch.code.slice_view(offset + 21, offset + 22) == [u8(bytecode.OpCode.return)]

	bf := ch.constants[const_offset + 1].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_4_anonymous_closures ==\n== fn() { a :: 66; fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }'@temp, bf.chunk)

		assert bf.chunk.code.len == 21

		assert bf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
		assert bf.chunk.code.slice_view(5, 8) == [u8(bytecode.OpCode.set_local), 0, 0]
		assert bf.chunk.code.slice_view(8, 11) == [u8(bytecode.OpCode.get_local), 0, 0]
		assert bf.chunk.code.slice_view(11, 17) == [u8(bytecode.OpCode.closure), 0, 0, 0, 1, 1]
		assert bf.chunk.code.slice_view(17, 20) == [u8(bytecode.OpCode.set_local), 0, 1]
		assert bf.chunk.code.slice_view(20, 21) == [u8(bytecode.OpCode.return)]

		cf := bf.chunk.constants[1].as_fn()
		{
			// cpres.vm.disassemble('test_chunk_state_4_anonymous_closures ==\n== fn[a]() { b :: 88; fn[a,b]() int { c :: 88; return glbl + a + b + c } }'@temp, cf.chunk)

			assert cf.chunk.code.len == 23

			assert cf.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
			assert cf.chunk.code.slice_view(5, 8) == [u8(bytecode.OpCode.set_local), 0, 0]
			assert cf.chunk.code.slice_view(8, 10) == [u8(bytecode.OpCode.get_free), 0]
			assert cf.chunk.code.slice_view(10, 13) == [u8(bytecode.OpCode.get_local), 0, 0]
			assert cf.chunk.code.slice_view(13, 19) == [u8(bytecode.OpCode.closure), 0, 0, 0, 1, 2]
			assert cf.chunk.code.slice_view(19, 22) == [u8(bytecode.OpCode.set_local), 0, 1]
			assert cf.chunk.code.slice_view(22, 23) == [u8(bytecode.OpCode.return)]

			df := cf.chunk.constants[1].as_fn()
			{
				// cpres.vm.disassemble('test_chunk_state_4_anonymous_closures ==\n== fn[a,b]() int { c :: 88; return glbl + a + b + c } }'@temp, df.chunk)

				assert df.chunk.code.len == 22

				assert df.chunk.code.slice_view(0, 5) == [u8(bytecode.OpCode.constant), 0, 0, 0, 0]
				assert df.chunk.code.slice_view(5, 8) == [u8(bytecode.OpCode.set_local), 0, 0]
				assert df.chunk.code.slice_view(8, 11) == [u8(bytecode.OpCode.get_global), 0, base]
				assert df.chunk.code.slice_view(11, 13) == [u8(bytecode.OpCode.get_free), 0]
				assert df.chunk.code.slice_view(13, 14) == [u8(bytecode.OpCode.add)]
				assert df.chunk.code.slice_view(14, 16) == [u8(bytecode.OpCode.get_free), 1]
				assert df.chunk.code.slice_view(16, 17) == [u8(bytecode.OpCode.add)]
				assert df.chunk.code.slice_view(17, 20) == [u8(bytecode.OpCode.get_local), 0, 0]
				assert df.chunk.code.slice_view(20, 21) == [u8(bytecode.OpCode.add)]
				assert df.chunk.code.slice_view(21, 22) == [u8(bytecode.OpCode.return_value)]

				assert df.chunk.constants.len == 1
			}

			assert cf.chunk.constants.len == 2
		}

		assert bf.chunk.constants.len == 2
	}
	assert ch.constants.len == const_offset + 2

	assert is_value(ch.constants[const_offset + 0], 55)
	assert ch.constants[const_offset + 1].as_fn() == bf

	cpres.run()

	assert cpres.is_program(cpres.vm.stack_pop())
	assert cpres.vm.stack_ip == 0
}

fn test_chunk_state_for_recursive_closure() {
	code := 'count_down :: fn(x int) int { return count_down(x - 1) }; count_down(1)'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset := context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_for_recursive_closure ==\n== ${code}'@temp, *ch)

	assert ops(ch, offset, a) == [bytecode.OpCode.closure, .set_global, .get_global, .constant, .call, .pop, .return]

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// cpres.vm.disassemble('test_chunk_state_for_recursive_closure ==\n== return count_down(x - 1)'@temp, bf.chunk)

		assert ops(&bf.chunk, 0, a) == [bytecode.OpCode.current_closure, .get_local, .constant, .subtract, .call, .return_value]

		assert bf.chunk.constants.len == 1
	}

	assert ch.constants.len == const_offset + 2

	assert ch.constants[const_offset + 0].as_fn() == bf
	assert is_value(ch.constants[const_offset + 1], 1)

	// NOTE: Program is an infinite loop so we do not run it:
	// cpres.run()
}

fn test_chunk_state_for_wrapped_recursive_closure() {
	code := '
wrapper :: fn() int {
  count_down :: fn(x int) int {
    return count_down(x - 1)
  }
  return count_down(1)
}
wrapper()'
	arena := mem.make_arena(cap: c_arena_cap)
	defer {
		arena.free()
	}
	a := arena.allocator()
	cpres := compile_program(code, a)
	defer {
		cpres.free()
	}
	ch := cpres.chunk()

	offset :: context_init_offset(ch)
	const_offset :: context_init_constants_count(ch)

	// cpres.vm.disassemble('test_chunk_state_for_wrapped_recursive_closure ==\n== ${code}'@temp, *ch)

	bf := ch.constants[const_offset + 0].as_fn()
	{
		// av.disassemble('${@FN} ==\n==\ncount_down :: fn(x int) int {\n  return count_down(x - 1)\n}\ncount_down(1)', // 	bf.chunk)

		assert ops(&bf.chunk, 0, a) == [bytecode.OpCode.closure, .set_local, .get_local, .constant, .call, .return_value]

		cf := bf.chunk.constants[0].as_fn()
		{
			// cpres.vm.disassemble('test_chunk_state_for_wrapped_recursive_closure ==\n== return count_down(x - 1)'@temp, cf.chunk)

			assert ops(&cf.chunk, 0, a) == [bytecode.OpCode.current_closure, .get_local, .constant, .subtract, .call, .return_value]

			assert cf.chunk.constants.len == 1
		}

		assert bf.chunk.constants.len == 2
	}

	assert ch.constants.len == const_offset + 1

	assert ch.constants[const_offset + 0].as_fn() == bf

	// NOTE: Program is an infinite loop so we do not run it:
	// cpres.run()
}
