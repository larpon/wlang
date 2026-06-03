import w.bytecode { OpCode }
import w.vm
import w.asserts

const m = &vm.Memory{}

fn test_last_popped_values_of_various_index_access_expressions() {
	code_and_result := {
		'[1, 2, 3][0]':                                  m.make_value(1)
		'[1 + 2, 3 * 4, 5 + 6][2]':                      m.make_value(11)
		'[1, 2, 3][1]':                                  m.make_value(2)
		'[1, 2, 3][0 + 2]':                              m.make_value(3)
		// TODO: does not work yet: '[[1, 1, 1]][0][0]': m.make_value(1)
		// TODO: should be checked as errors
		// '[][0]':                                         m.make_value(Null)
		// '[1, 2, 3][99]':                                 m.make_value(Null)
		// '[1][-1]':                                       m.make_value(Null)
		'#{1: 1, 2: 2}[1]':                              m.make_value(1)
		'#{1: 1, 2: 2}[2]':                              m.make_value(2)
		// TODO: should be checked as errors
		// '#{1: 1}[0]':                                    m.make_value(Null)
		// '#{}[0]':                                        m.make_value(Null)
		'#{"one": 1, "two": 2, "three": 3}["o" + "ne"]': m.make_value(1)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_array_index_assignment() {
	// int element arrays
	int_cases := {
		'arr := [1, 2, 3]; arr[1] = 42; arr[1]':                       m.make_value(42)
		'arr := [1, 2, 3]; arr[0] = 10; arr[2] = 30; arr[0] + arr[2]': m.make_value(40)
	}
	asserts.expect_last_popped_value(int_cases)!

	// f64 element arrays (float literals default to f64)
	f64_cases := {
		'arr := [1.5, 2.5, 3.5]; arr[1] = 9.5; arr[1]':                          m.make_value(9.5)
		'arr := [0.0, 0.0, 0.0]; arr[0] = 1.25; arr[2] = 2.75; arr[0] + arr[2]': m.make_value(4.0)
	}
	asserts.expect_last_popped_value(f64_cases)!

	// bool element arrays
	bool_cases := {
		'arr := [true, false, true]; arr[1] = true; arr[1]': m.make_value(true)
		'arr := [true, true, true]; arr[0] = false; arr[0]': m.make_value(false)
	}
	asserts.expect_last_popped_value(bool_cases)!

	// string element arrays (W strings are Structs; compared via vm.w_string_value helper)
	string_cases := {
		'arr := ["a", "b", "c"]; arr[2] = "z"; arr[2]':     m.w_string_value('z')
		'arr := ["hi", "there"]; arr[0] = "hello"; arr[0]': m.w_string_value('hello')
	}
	asserts.expect_last_popped_value(string_cases)!

	// TODO: add arrays of i8/i16/i32/i64/isize/u8/u16/u32/u64/usize/f32/char/rune when casts are fixed
}

// assert_tail checks that the last `expected.len` bytes of `code` match `expected`.
fn assert_tail(code []u8, expected []u8) {
	start := code.len - expected.len
	assert start >= 0, 'code (${code.len} bytes) shorter than expected tail (${expected.len} bytes)'
	assert code[start..] == expected, 'tail mismatch at offset ${start}: got ${code[start..]} expected ${expected}'
}

// assert_array_push_pattern checks that a push call pattern exists for the given
// element constant index and temp global index, starting at `offset` in `code`.
fn assert_array_push_pattern(code []u8, offset int, elem_ci u8, temp_gi u8, push_gi u8, arr_gi u8) {
	assert code[offset] == u8(OpCode.constant)
	assert code[offset + 1] == 0
	assert code[offset + 2] == 0
	assert code[offset + 3] == 0
	assert code[offset + 4] == elem_ci
	assert code[offset + 5] == u8(OpCode.set_global)
	assert code[offset + 6] == temp_gi
	assert code[offset + 7] == u8(OpCode.get_global)
	assert code[offset + 8] == push_gi
	assert code[offset + 9] == u8(OpCode.addr_of)
	assert code[offset + 10] == 1 // scope: global
	assert code[offset + 11] == arr_gi
	assert code[offset + 12] == u8(OpCode.addr_of)
	assert code[offset + 13] == 1 // scope: global
	assert code[offset + 14] == temp_gi
	assert code[offset + 15] == u8(OpCode.call)
	assert code[offset + 16] == 2
	assert code[offset + 17] == u8(OpCode.pop)
}

fn test_chunk_state_of_index_expression_on_array_init() ! {
	code := '[1, 2, 3][1 + 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == offset + 91
	assert chunk.constants.len == const_offset + 8

	// 0000
	assert chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert chunk.code[6..8] == [u8(OpCode.set_global), 0]
	// 0008
	assert chunk.code[8..14] == [u8(OpCode.closure), 0, 0, 0, 1, 0]
	// 0014
	assert chunk.code[14..16] == [u8(OpCode.set_global), 1]
	// 0016
	assert chunk.code[16..22] == [u8(OpCode.closure), 0, 0, 0, 2, 0]
	// 0022
	assert chunk.code[22..24] == [u8(OpCode.set_global), 2]
	// 0024
	assert chunk.code[24..30] == [u8(OpCode.closure), 0, 0, 0, 3, 0]
	// 0030
	assert chunk.code[30..32] == [u8(OpCode.set_global), 3]

	// 0000
	assert chunk.code[offset + 0..offset + 2] == [u8(OpCode.get_global), asserts.c_user_globals_base]
	// 0002
	assert chunk.code[offset + 2..offset + 7] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	// 0007
	assert chunk.code[offset + 7..offset + 12] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	// 0012
	assert chunk.code[offset + 12..offset + 17] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0017
	assert chunk.code[offset + 17..offset + 19] == [u8(OpCode.call), 3]
	// 0019
	assert chunk.code[offset + 19..offset + 21] == [u8(OpCode.set_global), 
		asserts.c_user_globals_base + 4]

	// 0021
	assert_array_push_pattern(chunk.code, offset + 21, u8(const_offset + 3),
		asserts.c_user_globals_base + 5, asserts.c_user_globals_base + 3,
		asserts.c_user_globals_base + 4)
	// 0039
	assert_array_push_pattern(chunk.code, offset + 39, u8(const_offset + 4),
		asserts.c_user_globals_base + 6, asserts.c_user_globals_base + 3,
		asserts.c_user_globals_base + 4)
	// 0057
	assert_array_push_pattern(chunk.code, offset + 57, u8(const_offset + 5),
		asserts.c_user_globals_base + 7, asserts.c_user_globals_base + 3,
		asserts.c_user_globals_base + 4)

	// 0075
	assert chunk.code[offset + 75..offset + 77] == [u8(OpCode.get_global), 
		asserts.c_user_globals_base + 4]
	// 0077
	assert chunk.code[offset + 77..offset + 82] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 6)]
	// 0082
	assert chunk.code[offset + 82..offset + 87] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 7)]
	// 0087
	assert chunk.code[offset + 87..offset + 88] == [u8(OpCode.add)]
	// 0088
	assert chunk.code[offset + 88..offset + 89] == [u8(OpCode.index)]
	// 0089
	assert chunk.code[offset + 89..offset + 90] == [u8(OpCode.pop)]
	// 0090
	assert chunk.code[offset + 90..offset + 91] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 3] == m.make_value(1)
	assert chunk.constants[const_offset + 4] == m.make_value(2)
	assert chunk.constants[const_offset + 5] == m.make_value(3)
	assert chunk.constants[const_offset + 6] == m.make_value(1)
	assert chunk.constants[const_offset + 7] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(3)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_index_expression_on_map_init() {
	code := '#{1: 2}[2 - 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 26

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0010
	assert acl.fun.chunk.code[offset + 10..offset + 12] == [u8(OpCode.map), 1]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 17] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 22] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0022
	assert acl.fun.chunk.code[offset + 22..offset + 23] == [u8(OpCode.subtract)]
	// 0023
	assert acl.fun.chunk.code[offset + 23..offset + 24] == [u8(OpCode.index)]
	// 0024
	assert acl.fun.chunk.code[offset + 24..offset + 25] == [u8(OpCode.pop)]
	// 0025
	assert acl.fun.chunk.code[offset + 25..offset + 26] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 4
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)
	assert acl.fun.chunk.constants[const_offset + 2] == m.make_value(2)
	assert acl.fun.chunk.constants[const_offset + 3] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(2)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
