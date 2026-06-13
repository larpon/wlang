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
	assert code[offset + 6] == temp_gi
	assert code[offset + 7] == u8(OpCode.get_global)
	assert code[offset + 8] == push_gi
	assert code[offset + 9] == u8(OpCode.addr_of)
	assert code[offset + 10] == 1 // scope: global
	assert code[offset + 11] == arr_gi
	assert code[offset + 12] == u8(w.Type.unknown) // (array struct)
	assert code[offset + 13] == u8(OpCode.addr_of)
	assert code[offset + 14] == 1 // scope: global
	assert code[offset + 15] == temp_gi
	assert code[offset + 16] == u8(w.Type.int) // `int` element
	assert code[offset + 17] == u8(OpCode.call)
	assert code[offset + 18] == 2
	assert code[offset + 19] == u8(OpCode.pop)
}

fn test_chunk_state_of_array_init_expression() ! {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk

	assert chunk.code.len == offset + 90
	assert chunk.constants.len == const_offset + 7

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0000
	assert chunk.code[offset + 0..offset + 2] == [u8(OpCode.get_global), asserts.c_user_globals_base]
	// 0002
	assert chunk.code[offset + 2..offset + 7] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	// 0007
	assert chunk.code[offset + 7..offset + 12] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	// 0012
	assert chunk.code[offset + 12..offset + 17] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0017 (elem_type arg to __new_array)
	assert chunk.code[offset + 17..offset + 22] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0022
	assert chunk.code[offset + 22..offset + 24] == [u8(OpCode.call), 4]
	// 0024
	assert chunk.code[offset + 24..offset + 26] == [u8(OpCode.set_global), 
		asserts.c_user_globals_base + 4]

	// 0026
	assert_array_push_pattern(chunk.code, offset + 26, u8(const_offset + 4),
		asserts.c_user_globals_base + 5, asserts.c_user_globals_base + 3,
		asserts.c_user_globals_base + 4)
	// 0046
	assert_array_push_pattern(chunk.code, offset + 46, u8(const_offset + 5),
		asserts.c_user_globals_base + 6, asserts.c_user_globals_base + 3,
		asserts.c_user_globals_base + 4)
	// 0066
	assert_array_push_pattern(chunk.code, offset + 66, u8(const_offset + 6),
		asserts.c_user_globals_base + 7, asserts.c_user_globals_base + 3,
		asserts.c_user_globals_base + 4)

	// 0086
	assert chunk.code[offset + 86..offset + 88] == [u8(OpCode.get_global), 
		asserts.c_user_globals_base + 4]
	// 0088
	assert chunk.code[offset + 88..offset + 89] == [u8(OpCode.pop)]
	// 0089
	assert chunk.code[offset + 89..offset + 90] == [u8(OpCode.return)]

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
	assert code[offset + 1] == temp_gi
	assert code[offset + 2] == u8(OpCode.get_global)
	assert code[offset + 3] == push_gi
	assert code[offset + 4] == u8(OpCode.addr_of)
	assert code[offset + 5] == 1 // scope: global
	assert code[offset + 6] == arr_gi
	assert code[offset + 7] == u8(w.Type.unknown) // (array struct)
	assert code[offset + 8] == u8(OpCode.addr_of)
	assert code[offset + 9] == 1 // scope: global
	assert code[offset + 10] == temp_gi
	assert code[offset + 11] == u8(w.Type.int) // `int` element
	assert code[offset + 12] == u8(OpCode.call)
	assert code[offset + 13] == 2
	assert code[offset + 14] == u8(OpCode.pop)
}

fn test_chunk_state_of_expressions_in_array_init_expression() ! {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == offset + 108
	assert chunk.constants.len == const_offset + 10

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0000
	assert chunk.code[offset + 0..offset + 2] == [u8(OpCode.get_global), asserts.c_user_globals_base]
	// 0002
	assert chunk.code[offset + 2..offset + 7] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 0)]
	// 0007
	assert chunk.code[offset + 7..offset + 12] == [u8(OpCode.constant), 0, 0, 0, u8(const_offset + 1)]
	// 0012
	assert chunk.code[offset + 12..offset + 17] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0017 (elem_type arg to __new_array)
	assert chunk.code[offset + 17..offset + 22] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0022
	assert chunk.code[offset + 22..offset + 24] == [u8(OpCode.call), 4]
	// 0024
	assert chunk.code[offset + 24..offset + 26] == [u8(OpCode.set_global), 
		asserts.c_user_globals_base + 4]

	// 0026
	assert chunk.code[offset + 26..offset + 31] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0031
	assert chunk.code[offset + 31..offset + 36] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 5)]
	// 0036
	assert chunk.code[offset + 36..offset + 37] == [u8(OpCode.add)]
	// 0037
	assert_array_push_tail(chunk.code, offset + 37, asserts.c_user_globals_base + 5,
		asserts.c_user_globals_base + 3, asserts.c_user_globals_base + 4)

	// 0052
	assert chunk.code[offset + 52..offset + 57] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 6)]
	// 0057
	assert chunk.code[offset + 57..offset + 62] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 7)]
	// 0062
	assert chunk.code[offset + 62..offset + 63] == [u8(OpCode.subtract)]
	// 0063
	assert_array_push_tail(chunk.code, offset + 63, asserts.c_user_globals_base + 6,
		asserts.c_user_globals_base + 3, asserts.c_user_globals_base + 4)

	// 0078
	assert chunk.code[offset + 78..offset + 83] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 8)]
	// 0083
	assert chunk.code[offset + 83..offset + 88] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 9)]
	// 0088
	assert chunk.code[offset + 88..offset + 89] == [u8(OpCode.multiply)]
	// 0089
	assert_array_push_tail(chunk.code, offset + 89, asserts.c_user_globals_base + 7,
		asserts.c_user_globals_base + 3, asserts.c_user_globals_base + 4)

	// 0104
	assert chunk.code[offset + 104..offset + 106] == [u8(OpCode.get_global), 
		asserts.c_user_globals_base + 4]
	// 0106
	assert chunk.code[offset + 106..offset + 107] == [u8(OpCode.pop)]
	// 0107
	assert chunk.code[offset + 107..offset + 108] == [u8(OpCode.return)]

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

	assert chunk.code.len == offset + 30
	assert chunk.constants.len == const_offset + 4

	// 0000
	assert chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert chunk.code[6..8] == [u8(OpCode.set_global), 0]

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
	assert chunk.code[offset + 17..offset + 22] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0022
	assert chunk.code[offset + 22..offset + 24] == [u8(OpCode.call), 4]
	// 0024
	assert chunk.code[offset + 24..offset + 26] == [u8(OpCode.set_global), 
		asserts.c_user_globals_base + 1]

	// 0026
	assert chunk.code[offset + 26..offset + 28] == [u8(OpCode.get_global), 
		asserts.c_user_globals_base + 1]
	// 0028
	assert chunk.code[offset + 28..offset + 29] == [u8(OpCode.pop)]
	// 0029
	assert chunk.code[offset + 29..offset + 30] == [u8(OpCode.return)]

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
