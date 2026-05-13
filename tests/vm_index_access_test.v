import w.bytecode { OpCode, Value, w_string_value }
import w.asserts

fn test_last_popped_values_of_various_index_access_expressions() {
	code_and_result := {
		'[1, 2, 3][0]':                                  Value(1)
		'[1 + 2, 3 * 4, 5 + 6][2]':                      Value(11)
		'[1, 2, 3][1]':                                  Value(2)
		'[1, 2, 3][0 + 2]':                              Value(3)
		// TODO: does not work yet: '[[1, 1, 1]][0][0]': Value(1)
		// TODO: should be checked as errors
		// '[][0]':                                         Value(Null)
		// '[1, 2, 3][99]':                                 Value(Null)
		// '[1][-1]':                                       Value(Null)
		'#{1: 1, 2: 2}[1]':                              Value(1)
		'#{1: 1, 2: 2}[2]':                              Value(2)
		// TODO: should be checked as errors
		// '#{1: 1}[0]':                                    Value(Null)
		// '#{}[0]':                                        Value(Null)
		'#{"one": 1, "two": 2, "three": 3}["o" + "ne"]': Value(1)
	}
	asserts.expect_last_popped_value(code_and_result)!
}

fn test_array_index_assignment() {
	// int element arrays
	int_cases := {
		'arr := [1, 2, 3]; arr[1] = 42; arr[1]':                       Value(42)
		'arr := [1, 2, 3]; arr[0] = 10; arr[2] = 30; arr[0] + arr[2]': Value(40)
	}
	asserts.expect_last_popped_value(int_cases)!

	// f64 element arrays (float literals default to f64)
	f64_cases := {
		'arr := [1.5, 2.5, 3.5]; arr[1] = 9.5; arr[1]':                          Value(9.5)
		'arr := [0.0, 0.0, 0.0]; arr[0] = 1.25; arr[2] = 2.75; arr[0] + arr[2]': Value(4.0)
	}
	asserts.expect_last_popped_value(f64_cases)!

	// bool element arrays
	bool_cases := {
		'arr := [true, false, true]; arr[1] = true; arr[1]': Value(true)
		'arr := [true, true, true]; arr[0] = false; arr[0]': Value(false)
	}
	asserts.expect_last_popped_value(bool_cases)!

	// string element arrays (W strings are Structs; compared via w_string_value helper)
	string_cases := {
		'arr := ["a", "b", "c"]; arr[2] = "z"; arr[2]':     w_string_value('z')
		'arr := ["hi", "there"]; arr[0] = "hello"; arr[0]': w_string_value('hello')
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
// Pattern: constant, set_global, get_global(push), get_global(arr), addr_of(scope, temp), call(2), pop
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
	assert code[offset + 9] == u8(OpCode.get_global)
	assert code[offset + 10] == arr_gi
	assert code[offset + 11] == u8(OpCode.addr_of)
	assert code[offset + 12] == 1 // scope: global
	assert code[offset + 13] == temp_gi
	assert code[offset + 14] == u8(OpCode.call)
	assert code[offset + 15] == 2
	assert code[offset + 16] == u8(OpCode.pop)
}

fn test_chunk_state_of_index_expression_on_array_init() ! {
	code := '[1, 2, 3][1 + 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == 120
	assert chunk.constants.len == 12

	// Builtin function definitions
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

	// __new_array(0, 3, elem_size) -> globals[4]
	// 0032
	assert chunk.code[32..34] == [u8(OpCode.get_global), 0]
	// 0034
	assert chunk.code[34..39] == [u8(OpCode.constant), 0, 0, 0, 4]
	// 0039
	assert chunk.code[39..44] == [u8(OpCode.constant), 0, 0, 0, 5]
	// 0044
	assert chunk.code[44..49] == [u8(OpCode.constant), 0, 0, 0, 6]
	// 0049
	assert chunk.code[49..51] == [u8(OpCode.call), 3]
	// 0051
	assert chunk.code[51..53] == [u8(OpCode.set_global), 4]

	// push calls for elements 1, 2, 3 (push_gi=3, arr_gi=4)
	// 0053
	assert_array_push_pattern(chunk.code, 53, 7, 5, 3, 4)
	// 0070
	assert_array_push_pattern(chunk.code, 70, 8, 6, 3, 4)
	// 0087
	assert_array_push_pattern(chunk.code, 87, 9, 7, 3, 4)

	// Index expression: arr[1 + 1]
	// 0104
	assert chunk.code[104..106] == [u8(OpCode.get_global), 4]
	// 0106
	assert chunk.code[106..111] == [u8(OpCode.constant), 0, 0, 0, 10]
	// 0111
	assert chunk.code[111..116] == [u8(OpCode.constant), 0, 0, 0, 11]
	// 0116
	assert chunk.code[116..117] == [u8(OpCode.add)]
	// 0117
	assert chunk.code[117..118] == [u8(OpCode.index)]
	// 0118
	assert chunk.code[118..119] == [u8(OpCode.pop)]
	// 0119
	assert chunk.code[119..120] == [u8(OpCode.return)]

	assert chunk.constants[4] == Value(0)
	assert chunk.constants[5] == Value(3)
	assert chunk.constants[7] == Value(1)
	assert chunk.constants[8] == Value(2)
	assert chunk.constants[9] == Value(3)
	assert chunk.constants[10] == Value(1)
	assert chunk.constants[11] == Value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(3)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_index_expression_on_map_init() {
	code := '#{1: 2}[2 - 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 26

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.map), 1]
	// 0012
	assert acl.fun.chunk.code[12..17] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0017
	assert acl.fun.chunk.code[17..22] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0022
	assert acl.fun.chunk.code[22..23] == [u8(OpCode.subtract)]
	// 0023
	assert acl.fun.chunk.code[23..24] == [u8(OpCode.index)]
	// 0024
	assert acl.fun.chunk.code[24..25] == [u8(OpCode.pop)]
	// 0025
	assert acl.fun.chunk.code[25..26] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4
	assert acl.fun.chunk.constants[0] == Value(1)
	assert acl.fun.chunk.constants[1] == Value(2)
	assert acl.fun.chunk.constants[2] == Value(2)
	assert acl.fun.chunk.constants[3] == Value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(2)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
