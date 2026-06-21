import w
import w.asserts
import w.bytecode { OpCode }
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_array_init_expressions() ! {
	// TODO:figure out how pointer comparison should work in W.
	// code_and_result := {
	// 	'[]int{}':               asserts.make_array_value('[]int{}')!
	// 	'[1, 2, 3]':             asserts.make_array_value('[1, 2, 3]')!
	// 	'[1 + 2, 3 * 4, 5 + 6]': asserts.make_array_value('[3, 12, 11]')!
	// }
	// asserts.expect_last_popped_value(code_and_result)!
}

fn assert_array_push_pattern(code []u8, offset int, elem_ci u8, temp_gi u8, push_gi u8, arr_gi u8) {
	assert code[offset] == u8(OpCode.constant)
	assert code[offset + 1] == 0
	assert code[offset + 2] == 0
	assert code[offset + 3] == 0
	assert code[offset + 4] == elem_ci
	assert code[offset + 5] == u8(OpCode.set_global)
	assert code[offset + 6] == 0 // slot high byte
	assert code[offset + 7] == temp_gi
	assert code[offset + 8] == u8(OpCode.get_global)
	assert code[offset + 9] == 0 // slot high byte
	assert code[offset + 10] == push_gi
	assert code[offset + 11] == u8(OpCode.addr_of)
	assert code[offset + 12] == 1 // scope: global
	assert code[offset + 13] == 0 // slot high byte
	assert code[offset + 14] == arr_gi
	assert code[offset + 15] == u8(w.Type.unknown) // (array struct)
	assert code[offset + 16] == u8(OpCode.addr_of)
	assert code[offset + 17] == 1 // scope: global
	assert code[offset + 18] == 0 // slot high byte
	assert code[offset + 19] == temp_gi
	assert code[offset + 20] == u8(w.Type.int) // `int` element
	assert code[offset + 21] == u8(OpCode.call)
	assert code[offset + 22] == 2
	assert code[offset + 23] == u8(OpCode.pop)
}

fn test_chunk_state_of_array_init_expression() ! {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk

	assert chunk.code.len == offset + 105
	assert chunk.constants.len == const_offset + 7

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
	assert chunk.code[offset + 103..offset + 104] == [u8(OpCode.pop)]
	// 0104
	assert chunk.code[offset + 104..offset + 105] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 0] == m.make_value(0)
	assert chunk.constants[const_offset + 1] == m.make_value(3)
	assert chunk.constants[const_offset + 4] == m.make_value(1)
	assert chunk.constants[const_offset + 5] == m.make_value(2)
	assert chunk.constants[const_offset + 6] == m.make_value(3)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[1, 2, 3]')!) == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn assert_array_push_tail(code []u8, offset int, temp_gi u8, push_gi u8, arr_gi u8) {
	assert code[offset] == u8(OpCode.set_global)
	assert code[offset + 1] == 0 // slot high byte
	assert code[offset + 2] == temp_gi
	assert code[offset + 3] == u8(OpCode.get_global)
	assert code[offset + 4] == 0 // slot high byte
	assert code[offset + 5] == push_gi
	assert code[offset + 6] == u8(OpCode.addr_of)
	assert code[offset + 7] == 1 // scope: global
	assert code[offset + 8] == 0 // slot high byte
	assert code[offset + 9] == arr_gi
	assert code[offset + 10] == u8(w.Type.unknown) // (array struct)
	assert code[offset + 11] == u8(OpCode.addr_of)
	assert code[offset + 12] == 1 // scope: global
	assert code[offset + 13] == 0 // slot high byte
	assert code[offset + 14] == temp_gi
	assert code[offset + 15] == u8(w.Type.int) // `int` element
	assert code[offset + 16] == u8(OpCode.call)
	assert code[offset + 17] == 2
	assert code[offset + 18] == u8(OpCode.pop)
}

fn test_chunk_state_of_expressions_in_array_init_expression() ! {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == offset + 123
	assert chunk.constants.len == const_offset + 10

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
	assert chunk.code[offset + 28..offset + 33] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0033
	assert chunk.code[offset + 33..offset + 38] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 5)]
	// 0038
	assert chunk.code[offset + 38..offset + 39] == [u8(OpCode.add)]
	// 0039
	assert_array_push_tail(chunk.code, offset + 39, asserts.c_user_globals_base + 6,
		asserts.c_user_globals_base + 2, asserts.c_user_globals_base + 5)

	// 0058
	assert chunk.code[offset + 58..offset + 63] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 6)]
	// 0063
	assert chunk.code[offset + 63..offset + 68] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 7)]
	// 0068
	assert chunk.code[offset + 68..offset + 69] == [u8(OpCode.subtract)]
	// 0069
	assert_array_push_tail(chunk.code, offset + 69, asserts.c_user_globals_base + 7,
		asserts.c_user_globals_base + 2, asserts.c_user_globals_base + 5)

	// 0088
	assert chunk.code[offset + 88..offset + 93] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 8)]
	// 0093
	assert chunk.code[offset + 93..offset + 98] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 9)]
	// 0098
	assert chunk.code[offset + 98..offset + 99] == [u8(OpCode.multiply)]
	// 0099
	assert_array_push_tail(chunk.code, offset + 99, asserts.c_user_globals_base + 8,
		asserts.c_user_globals_base + 2, asserts.c_user_globals_base + 5)

	// 0118
	assert chunk.code[offset + 118..offset + 121] == [u8(OpCode.get_global), 0,
		asserts.c_user_globals_base + 5]
	// 0121
	assert chunk.code[offset + 121..offset + 122] == [u8(OpCode.pop)]
	// 0122
	assert chunk.code[offset + 122..offset + 123] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 4] == m.make_value(1)
	assert chunk.constants[const_offset + 5] == m.make_value(2)
	assert chunk.constants[const_offset + 6] == m.make_value(3)
	assert chunk.constants[const_offset + 7] == m.make_value(4)
	assert chunk.constants[const_offset + 8] == m.make_value(5)
	assert chunk.constants[const_offset + 9] == m.make_value(6)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[3, -1, 30]')!) == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_empty_array_init_expression() ! {
	code := '[]int{}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk

	assert chunk.code.len == offset + 33
	assert chunk.constants.len == const_offset + 4

	// 0000
	assert chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert chunk.code[6..9] == [u8(OpCode.set_global), 0, 0]

	// 0000
	assert chunk.code[offset + 0..offset + 3] == [u8(OpCode.get_global), 0, asserts.c_user_globals_base - 2]
	// 0003
	assert chunk.code[offset + 3..offset + 8] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	// 0008
	assert chunk.code[offset + 8..offset + 13] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	// 0013
	assert chunk.code[offset + 13..offset + 18] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0018
	assert chunk.code[offset + 18..offset + 23] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0023
	assert chunk.code[offset + 23..offset + 25] == [u8(OpCode.call), 4]
	// 0025
	assert chunk.code[offset + 25..offset + 28] == [u8(OpCode.set_global), 0, 
		asserts.c_user_globals_base + 1]

	// 0028
	assert chunk.code[offset + 28..offset + 31] == [u8(OpCode.get_global), 0, 
		asserts.c_user_globals_base + 1]
	// 0031
	assert chunk.code[offset + 31..offset + 32] == [u8(OpCode.pop)]
	// 0032
	assert chunk.code[offset + 32..offset + 33] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 0] == m.make_value(0) // len
	assert chunk.constants[const_offset + 1] == m.make_value(0) // cap

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[]int{}')!) == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_array_init_with_elements_in_program() {
	asserts.interpret_code('fn main() { a := [1, 2, 3]; assert a.len == 3; assert a[0] == 1; assert a[1] == 2; assert a[2] == 3 }')!
}

fn test_array_init_empty_in_program() {
	asserts.interpret_code('fn main() { a := []int{}; assert a.len == 0 }')!
}

fn test_array_init_script_mode_len() {
	code_and_result := {
		'a := []int{}; a.len':               m.make_value(0)
		'a := [1, 2, 3]; a.len':             m.make_value(3)
		'a := [1 + 2, 3 * 4, 5 + 6]; a.len': m.make_value(3)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
