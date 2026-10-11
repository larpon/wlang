import w
import w.bytecode
import w.vm
import w.asserts

const m = &vm.Memory{}

fn test_last_popped_values_of_various_index_access_expressions() {
	code_and_result := {
		'[1, 2, 3][0]':                                           m.make_value(1)
		'[1 + 2, 3 * 4, 5 + 6][2]':                               m.make_value(11)
		'[1, 2, 3][1]':                                           m.make_value(2)
		'[1, 2, 3][0 + 2]':                                       m.make_value(3)
		'[[1, 1, 1]][0][0]':                                      m.make_value(1)
		// TODO: should be checked as errors
		// '[][0]':                                         m.make_value(Null)
		// '[1, 2, 3][99]':                                 m.make_value(Null)
		// '[1][-1]':                                       m.make_value(Null)
		'#{1: 1, 2: 2}[1]':                                       m.make_value(1)
		'#{1: 1, 2: 2}[2]':                                       m.make_value(2)
		// TODO: should be checked as errors
		// '#{1: 1}[0]':                                    m.make_value(Null)
		// '#{}[0]':                                        m.make_value(Null)
		'k := "o"; #{"one": 1, "two": 2, "three": 3}["\${k}ne"]': m.make_value(1)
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
		'arr := ["a", "b", "c"]; arr[2] = "z"; arr[2]':     m.string_value('z')
		'arr := ["hi", "there"]; arr[0] = "hello"; arr[0]': m.string_value('hello')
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
fn test_chunk_state_of_index_expression_on_array_init() ! {
	code := '[1, 2, 3][1 + 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert asserts.op_names(chunk, offset) == ['global_addr', 'get_global', 'constant', 'constant',
		'constant', 'constant', 'call', 'store', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'load', 'constant', 'constant',
		'add', 'array_index', 'load', 'pop', 'return']
	assert chunk.constants.len == const_offset + 9

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0018 (elem_type arg to __new_array)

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
