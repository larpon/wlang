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
	assert code[offset + 12] == u8(OpCode.addr_of)
	assert code[offset + 13] == 1 // scope: global
	assert code[offset + 14] == temp_gi
	assert code[offset + 15] == u8(OpCode.call)
	assert code[offset + 16] == 2
	assert code[offset + 17] == u8(OpCode.pop)
}

fn test_chunk_state_of_array_init_expression() ! {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk

	assert chunk.code.len == offset + 79
	assert chunk.constants.len == const_offset + 6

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
	assert chunk.code[offset + 77..offset + 78] == [u8(OpCode.pop)]
	// 0078
	assert chunk.code[offset + 78..offset + 79] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 0] == m.make_value(0)
	assert chunk.constants[const_offset + 1] == m.make_value(3)
	assert chunk.constants[const_offset + 3] == m.make_value(1)
	assert chunk.constants[const_offset + 4] == m.make_value(2)
	assert chunk.constants[const_offset + 5] == m.make_value(3)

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
	assert code[offset + 7] == u8(OpCode.addr_of)
	assert code[offset + 8] == 1 // scope: global
	assert code[offset + 9] == temp_gi
	assert code[offset + 10] == u8(OpCode.call)
	assert code[offset + 11] == 2
	assert code[offset + 12] == u8(OpCode.pop)
}

fn test_chunk_state_of_expressions_in_array_init_expression() ! {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == offset + 97
	assert chunk.constants.len == const_offset + 9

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
	assert chunk.code[offset + 21..offset + 26] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0026
	assert chunk.code[offset + 26..offset + 31] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0031
	assert chunk.code[offset + 31..offset + 32] == [u8(OpCode.add)]
	// 0032
	assert_array_push_tail(chunk.code, offset + 32, asserts.c_user_globals_base + 5,
		asserts.c_user_globals_base + 3, asserts.c_user_globals_base + 4)

	// 0045
	assert chunk.code[offset + 45..offset + 50] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 5)]
	// 0050
	assert chunk.code[offset + 50..offset + 55] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 6)]
	// 0055
	assert chunk.code[offset + 55..offset + 56] == [u8(OpCode.subtract)]
	// 0056
	assert_array_push_tail(chunk.code, offset + 56, asserts.c_user_globals_base + 6,
		asserts.c_user_globals_base + 3, asserts.c_user_globals_base + 4)

	// 0069
	assert chunk.code[offset + 69..offset + 74] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 7)]
	// 0074
	assert chunk.code[offset + 74..offset + 79] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 8)]
	// 0079
	assert chunk.code[offset + 79..offset + 80] == [u8(OpCode.multiply)]
	// 0080
	assert_array_push_tail(chunk.code, offset + 80, asserts.c_user_globals_base + 7,
		asserts.c_user_globals_base + 3, asserts.c_user_globals_base + 4)

	// 0093
	assert chunk.code[offset + 93..offset + 95] == [u8(OpCode.get_global), 
		asserts.c_user_globals_base + 4]
	// 0095
	assert chunk.code[offset + 95..offset + 96] == [u8(OpCode.pop)]
	// 0096
	assert chunk.code[offset + 96..offset + 97] == [u8(OpCode.return)]

	assert chunk.constants[const_offset + 3] == m.make_value(1)
	assert chunk.constants[const_offset + 4] == m.make_value(2)
	assert chunk.constants[const_offset + 5] == m.make_value(3)
	assert chunk.constants[const_offset + 6] == m.make_value(4)
	assert chunk.constants[const_offset + 7] == m.make_value(5)
	assert chunk.constants[const_offset + 8] == m.make_value(6)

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

	assert chunk.code.len == offset + 25
	assert chunk.constants.len == const_offset + 3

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
	assert chunk.code[offset + 17..offset + 19] == [u8(OpCode.call), 3]
	// 0019
	assert chunk.code[offset + 19..offset + 21] == [u8(OpCode.set_global), 
		asserts.c_user_globals_base + 1]

	// 0021
	assert chunk.code[offset + 21..offset + 23] == [u8(OpCode.get_global), 
		asserts.c_user_globals_base + 1]
	// 0023
	assert chunk.code[offset + 23..offset + 24] == [u8(OpCode.pop)]
	// 0024
	assert chunk.code[offset + 24..offset + 25] == [u8(OpCode.return)]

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
