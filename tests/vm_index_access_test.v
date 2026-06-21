import w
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
	assert code[offset + 6] == 0 // high byte of u16 slot
	assert code[offset + 7] == temp_gi
	assert code[offset + 8] == u8(OpCode.get_global)
	assert code[offset + 9] == 0 // high byte of u16 slot
	assert code[offset + 10] == push_gi
	assert code[offset + 11] == u8(OpCode.addr_of)
	assert code[offset + 12] == 1 // scope: global
	assert code[offset + 13] == 0 // high byte of u16 slot
	assert code[offset + 14] == arr_gi
	assert code[offset + 15] == u8(w.Type.unknown) // (array struct)
	assert code[offset + 16] == u8(OpCode.addr_of)
	assert code[offset + 17] == 1 // scope: global
	assert code[offset + 18] == 0 // high byte of u16 slot
	assert code[offset + 19] == temp_gi
	assert code[offset + 20] == u8(w.Type.int) // `int` element
	assert code[offset + 21] == u8(OpCode.call)
	assert code[offset + 22] == 2
	assert code[offset + 23] == u8(OpCode.pop)
}

fn test_chunk_state_of_index_expression_on_array_init() ! {
	code := '[1, 2, 3][1 + 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == offset + 117
	assert chunk.constants.len == const_offset + 9

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0000
	assert chunk.code[offset + 0..offset + 3] == [u8(OpCode.get_global), 0, asserts.c_user_globals_base - 1]
	// 0003
	assert chunk.code[offset + 3..offset + 8] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	// 0008
	assert chunk.code[offset + 8..offset + 13] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	// 0013
	assert chunk.code[offset + 13..offset + 18] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0018 (elem_type arg to __new_array)
	assert chunk.code[offset + 18..offset + 23] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0023
	assert chunk.code[offset + 23..offset + 25] == [u8(OpCode.call), 4]
	// 0025
	assert chunk.code[offset + 25..offset + 28] == [u8(OpCode.set_global), 0, 
		asserts.c_user_globals_base + 5]

	// 0028
	assert_array_push_pattern(chunk.code, offset + 28, u8(const_offset + 4),
		asserts.c_user_globals_base + 6, asserts.c_user_globals_base + 2,
		asserts.c_user_globals_base + 5)
	// 0052
	assert_array_push_pattern(chunk.code, offset + 52, u8(const_offset + 5),
		asserts.c_user_globals_base + 7, asserts.c_user_globals_base + 2,
		asserts.c_user_globals_base + 5)
	// 0076
	assert_array_push_pattern(chunk.code, offset + 76, u8(const_offset + 6),
		asserts.c_user_globals_base + 8, asserts.c_user_globals_base + 2,
		asserts.c_user_globals_base + 5)

	// 0100
	assert chunk.code[offset + 100..offset + 103] == [u8(OpCode.get_global), 0,
		asserts.c_user_globals_base + 5]
	// 0103
	assert chunk.code[offset + 103..offset + 108] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 7)]
	// 0108
	assert chunk.code[offset + 108..offset + 113] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 8)]
	// 0113
	assert chunk.code[offset + 113..offset + 114] == [u8(OpCode.add)]
	// 0114
	assert chunk.code[offset + 114..offset + 115] == [u8(OpCode.index)]
	// 0115
	assert chunk.code[offset + 115..offset + 116] == [u8(OpCode.pop)]
	// 0116
	assert chunk.code[offset + 116..offset + 117] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 4] == m.make_value(1)
	assert chunk.constants[const_offset + 5] == m.make_value(2)
	assert chunk.constants[const_offset + 6] == m.make_value(3)
	assert chunk.constants[const_offset + 7] == m.make_value(1)
	assert chunk.constants[const_offset + 8] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(3)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_index_expression_on_map_init() {
	mut av, acl, facts := asserts.compile_code('#{1: 2}[2 - 1]')!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == m.make_value(2)
}
