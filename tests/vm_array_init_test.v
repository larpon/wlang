import w.asserts
import w.bytecode { OpCode, Value }

fn test_last_popped_values_of_array_init_expressions() ! {
	// TODO:figure out how pointer comparison should work in W.
	// code_and_result := {
	// 	'[]int{}':               asserts.make_array_value('[]int{}')!
	// 	'[1, 2, 3]':             asserts.make_array_value('[1, 2, 3]')!
	// 	'[1 + 2, 3 * 4, 5 + 6]': asserts.make_array_value('[3, 12, 11]')!
	// }
	// asserts.expect_last_popped_value(code_and_result)!
}

// assert_array_push_pattern checks that a push call pattern for a single-constant element
// exists at `offset`. Pattern: constant, set_global, get_global(push), get_global(arr),
// addr_of(1, temp), call(2), pop - 14 bytes.
fn assert_array_push_pattern(code []u8, offset int, elem_ci u8, temp_gi u8, push_gi u8, arr_gi u8) {
	assert code[offset] == u8(OpCode.constant)
	assert code[offset + 1] == elem_ci
	assert code[offset + 2] == u8(OpCode.set_global)
	assert code[offset + 3] == temp_gi
	assert code[offset + 4] == u8(OpCode.get_global)
	assert code[offset + 5] == push_gi
	assert code[offset + 6] == u8(OpCode.get_global)
	assert code[offset + 7] == arr_gi
	assert code[offset + 8] == u8(OpCode.addr_of)
	assert code[offset + 9] == 1 // scope: global
	assert code[offset + 10] == temp_gi
	assert code[offset + 11] == u8(OpCode.call)
	assert code[offset + 12] == 2
	assert code[offset + 13] == u8(OpCode.pop)
}

fn test_chunk_state_of_array_init_expression() ! {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == 78
	assert chunk.constants.len == 10

	// Builtin function definitions
	// 0000
	assert chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert chunk.code[3..5] == [u8(OpCode.set_global), 0]
	// 0005
	assert chunk.code[5..8] == [u8(OpCode.closure), 1, 0]
	// 0008
	assert chunk.code[8..10] == [u8(OpCode.set_global), 1]
	// 0010
	assert chunk.code[10..13] == [u8(OpCode.closure), 2, 0]
	// 0013
	assert chunk.code[13..15] == [u8(OpCode.set_global), 2]
	// 0015
	assert chunk.code[15..18] == [u8(OpCode.closure), 3, 0]
	// 0018
	assert chunk.code[18..20] == [u8(OpCode.set_global), 3]

	// __new_array(0, 3, elem_size) -> globals[4]
	// 0020
	assert chunk.code[20..22] == [u8(OpCode.get_global), 0]
	// 0022
	assert chunk.code[22..24] == [u8(OpCode.constant), 4]
	// 0024
	assert chunk.code[24..26] == [u8(OpCode.constant), 5]
	// 0026
	assert chunk.code[26..28] == [u8(OpCode.constant), 6]
	// 0028
	assert chunk.code[28..30] == [u8(OpCode.call), 3]
	// 0030
	assert chunk.code[30..32] == [u8(OpCode.set_global), 4]

	// push calls for elements 1, 2, 3 (push_gi=3, arr_gi=4)
	// 0032
	assert_array_push_pattern(chunk.code, 32, 7, 5, 3, 4)
	// 0046
	assert_array_push_pattern(chunk.code, 46, 8, 6, 3, 4)
	// 0060
	assert_array_push_pattern(chunk.code, 60, 9, 7, 3, 4)

	// Tail: get_global(arr), pop, return
	// 0074
	assert chunk.code[74..76] == [u8(OpCode.get_global), 4]
	// 0076
	assert chunk.code[76..77] == [u8(OpCode.pop)]
	// 0077
	assert chunk.code[77..78] == [u8(OpCode.return)]

	assert chunk.constants[4] == Value(0)
	assert chunk.constants[5] == Value(3)
	assert chunk.constants[7] == Value(1)
	assert chunk.constants[8] == Value(2)
	assert chunk.constants[9] == Value(3)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[1, 2, 3]')!) == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

// assert_array_push_tail checks the set_global(temp) + get_global(push) + get_global(arr) +
// addr_of(1, temp) + call(2) + pop sequence that follows the element expression evaluation.
fn assert_array_push_tail(code []u8, offset int, temp_gi u8, push_gi u8, arr_gi u8) {
	assert code[offset] == u8(OpCode.set_global)
	assert code[offset + 1] == temp_gi
	assert code[offset + 2] == u8(OpCode.get_global)
	assert code[offset + 3] == push_gi
	assert code[offset + 4] == u8(OpCode.get_global)
	assert code[offset + 5] == arr_gi
	assert code[offset + 6] == u8(OpCode.addr_of)
	assert code[offset + 7] == 1 // scope: global
	assert code[offset + 8] == temp_gi
	assert code[offset + 9] == u8(OpCode.call)
	assert code[offset + 10] == 2
	assert code[offset + 11] == u8(OpCode.pop)
}

fn test_chunk_state_of_expressions_in_array_init_expression() ! {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == 87
	assert chunk.constants.len == 13

	// Builtin function definitions
	// 0000
	assert chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert chunk.code[3..5] == [u8(OpCode.set_global), 0]
	// 0005
	assert chunk.code[5..8] == [u8(OpCode.closure), 1, 0]
	// 0008
	assert chunk.code[8..10] == [u8(OpCode.set_global), 1]
	// 0010
	assert chunk.code[10..13] == [u8(OpCode.closure), 2, 0]
	// 0013
	assert chunk.code[13..15] == [u8(OpCode.set_global), 2]
	// 0015
	assert chunk.code[15..18] == [u8(OpCode.closure), 3, 0]
	// 0018
	assert chunk.code[18..20] == [u8(OpCode.set_global), 3]

	// __new_array(0, 3, elem_size) -> globals[4]
	// 0020
	assert chunk.code[20..22] == [u8(OpCode.get_global), 0]
	// 0022
	assert chunk.code[22..24] == [u8(OpCode.constant), 4]
	// 0024
	assert chunk.code[24..26] == [u8(OpCode.constant), 5]
	// 0026
	assert chunk.code[26..28] == [u8(OpCode.constant), 6]
	// 0028
	assert chunk.code[28..30] == [u8(OpCode.call), 3]
	// 0030
	assert chunk.code[30..32] == [u8(OpCode.set_global), 4]

	// push(1 + 2): constant(1), constant(2), add, then push tail
	// 0032
	assert chunk.code[32..34] == [u8(OpCode.constant), 7]
	// 0034
	assert chunk.code[34..36] == [u8(OpCode.constant), 8]
	// 0036
	assert chunk.code[36..37] == [u8(OpCode.add)]
	// 0037
	assert_array_push_tail(chunk.code, 37, 5, 3, 4)

	// push(3 - 4): constant(3), constant(4), subtract, then push tail
	// 0049
	assert chunk.code[49..51] == [u8(OpCode.constant), 9]
	// 0051
	assert chunk.code[51..53] == [u8(OpCode.constant), 10]
	// 0053
	assert chunk.code[53..54] == [u8(OpCode.subtract)]
	// 0054
	assert_array_push_tail(chunk.code, 54, 6, 3, 4)

	// push(5 * 6): constant(5), constant(6), multiply, then push tail
	// 0066
	assert chunk.code[66..68] == [u8(OpCode.constant), 11]
	// 0068
	assert chunk.code[68..70] == [u8(OpCode.constant), 12]
	// 0070
	assert chunk.code[70..71] == [u8(OpCode.multiply)]
	// 0071
	assert_array_push_tail(chunk.code, 71, 7, 3, 4)

	// Tail: get_global(arr), pop, return
	// 0083
	assert chunk.code[83..85] == [u8(OpCode.get_global), 4]
	// 0085
	assert chunk.code[85..86] == [u8(OpCode.pop)]
	// 0086
	assert chunk.code[86..87] == [u8(OpCode.return)]

	assert chunk.constants[4] == Value(0)
	assert chunk.constants[5] == Value(3)
	assert chunk.constants[7] == Value(1)
	assert chunk.constants[8] == Value(2)
	assert chunk.constants[9] == Value(3)
	assert chunk.constants[10] == Value(4)
	assert chunk.constants[11] == Value(5)
	assert chunk.constants[12] == Value(6)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[3, -1, 30]')!) == Value(true)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_empty_array_init_expression() ! {
	code := '[]int{}'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == 21
	assert chunk.constants.len == 4

	// Builtin function definition: __new_array
	// 0000
	assert chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
	// 0003
	assert chunk.code[3..5] == [u8(OpCode.set_global), 0]

	// __new_array(0, 0, elem_size) -> globals[1]
	// 0005
	assert chunk.code[5..7] == [u8(OpCode.get_global), 0]
	// 0007
	assert chunk.code[7..9] == [u8(OpCode.constant), 1]
	// 0009
	assert chunk.code[9..11] == [u8(OpCode.constant), 2]
	// 0011
	assert chunk.code[11..13] == [u8(OpCode.constant), 3]
	// 0013
	assert chunk.code[13..15] == [u8(OpCode.call), 3]
	// 0015
	assert chunk.code[15..17] == [u8(OpCode.set_global), 1]

	// Tail: get_global(arr), pop, return
	// 0017
	assert chunk.code[17..19] == [u8(OpCode.get_global), 1]
	// 0019
	assert chunk.code[19..20] == [u8(OpCode.pop)]
	// 0020
	assert chunk.code[20..21] == [u8(OpCode.return)]

	assert chunk.constants[1] == Value(0) // len
	assert chunk.constants[2] == Value(0) // cap
	// constants[3] is elem_size (platform-dependent)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[]int{}')!) == Value(true)
	assert av.stack_pop() == Value(acl)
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
		'a := []int{}; a.len':               Value(0)
		'a := [1, 2, 3]; a.len':             Value(3)
		'a := [1 + 2, 3 * 4, 5 + 6]; a.len': Value(3)
	}
	asserts.expect_last_popped_value(code_and_result)!
}
