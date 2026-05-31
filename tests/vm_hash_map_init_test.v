import w.bytecode { Map, OpCode }
import w.vm
import w.asserts

const m = &vm.Memory{}

fn test_last_popped_values_of_map_init_expressions() {
	code_and_result := {
		// TODO: '{}': Should error
		// TODO: '#{}': Should error
		'#{1: 2, 3: 4, 5: 6}':           m.make_value(Map.create(m.make_value(1), m.make_value(2),
			m.make_value(3), m.make_value(4), m.make_value(5), m.make_value(6)))
		'#{1: 2 + 3, 4: 5 * 6}':         m.make_value(Map.create(m.make_value(1), m.make_value(5),
			m.make_value(4), m.make_value(30)))
		'#[string]string{}':             m.make_value(Map{})
		'#{1: 2, 2: 3}':                 m.make_value(Map.create(m.make_value(1), m.make_value(2),
			m.make_value(2), m.make_value(3)))
		'#{1 + 1: 2 * 2, 3 + 3: 4 * 4}': m.make_value(Map.create(m.make_value(2), m.make_value(4),
			m.make_value(6), m.make_value(16)))
		// TODO: correctly gives an error, but it is not checked anywhere ... '{1 + 1: 2 * 2, 3 + 3: 4 * 4}': m.make_value(Map.create(m.make_value(2), m.make_value(4), m.make_value(6), m.make_value(16)))
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_chunk_state_of_empty_map() {
	code := '#[int]int{}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 4

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 2] == [u8(OpCode.map), 0]
	// 0002
	assert acl.fun.chunk.code[offset + 2..offset + 3] == [u8(OpCode.pop)]
	// 0003
	assert acl.fun.chunk.code[offset + 3..offset + 4] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 0

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Map{})
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_map_init_expression() {
	code := '#{1: 2, 3: 4, 5: 6}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 34

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0010
	assert acl.fun.chunk.code[offset + 10..offset + 15] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 20] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 25] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0025
	assert acl.fun.chunk.code[offset + 25..offset + 30] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 5)]
	// 0030
	assert acl.fun.chunk.code[offset + 30..offset + 32] == [u8(OpCode.map), 3]
	// 0032
	assert acl.fun.chunk.code[offset + 32..offset + 33] == [u8(OpCode.pop)]
	// 0033
	assert acl.fun.chunk.code[offset + 33..offset + 34] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 6
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)
	assert acl.fun.chunk.constants[const_offset + 2] == m.make_value(3)
	assert acl.fun.chunk.constants[const_offset + 3] == m.make_value(4)
	assert acl.fun.chunk.constants[const_offset + 4] == m.make_value(5)
	assert acl.fun.chunk.constants[const_offset + 5] == m.make_value(6)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Map.create(m.make_value(1), m.make_value(2),
		m.make_value(3), m.make_value(4), m.make_value(5), m.make_value(6)))
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
