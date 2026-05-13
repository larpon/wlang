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
// addr_of(1, temp), call(2), pop - 17 bytes.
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

fn test_chunk_state_of_array_init_expression() ! {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert chunk.code.len == 108
	assert chunk.constants.len == 10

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

	// Tail: get_global(arr), pop, return
	// 0104
	assert chunk.code[104..106] == [u8(OpCode.get_global), 4]
	// 0106
	assert chunk.code[106..107] == [u8(OpCode.pop)]
	// 0107
	assert chunk.code[107..108] == [u8(OpCode.return)]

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
	assert chunk.code.len == 126
	assert chunk.constants.len == 13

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

	// push(1 + 2): constant(1), constant(2), add, then push tail
	// 0053
	assert chunk.code[53..58] == [u8(OpCode.constant), 0, 0, 0, 7]
	// 0058
	assert chunk.code[58..63] == [u8(OpCode.constant), 0, 0, 0, 8]
	// 0063
	assert chunk.code[63..64] == [u8(OpCode.add)]
	// 0064
	assert_array_push_tail(chunk.code, 64, 5, 3, 4)

	// push(3 - 4): constant(3), constant(4), subtract, then push tail
	// 0076
	assert chunk.code[76..81] == [u8(OpCode.constant), 0, 0, 0, 9]
	// 0081
	assert chunk.code[81..86] == [u8(OpCode.constant), 0, 0, 0, 10]
	// 0086
	assert chunk.code[86..87] == [u8(OpCode.subtract)]
	// 0087
	assert_array_push_tail(chunk.code, 87, 6, 3, 4)

	// push(5 * 6): constant(5), constant(6), multiply, then push tail
	// 0099
	assert chunk.code[99..104] == [u8(OpCode.constant), 0, 0, 0, 11]
	// 0104
	assert chunk.code[104..109] == [u8(OpCode.constant), 0, 0, 0, 12]
	// 0109
	assert chunk.code[109..110] == [u8(OpCode.multiply)]
	// 0110
	assert_array_push_tail(chunk.code, 110, 7, 3, 4)

	// Tail: get_global(arr), pop, return
	// 0122
	assert chunk.code[122..124] == [u8(OpCode.get_global), 4]
	// 0124
	assert chunk.code[124..125] == [u8(OpCode.pop)]
	// 0125
	assert chunk.code[125..126] == [u8(OpCode.return)]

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
	assert chunk.code.len == 33
	assert chunk.constants.len == 4

	// Builtin function definition: __new_array
	// 0000
	assert chunk.code[0..6] == [u8(OpCode.closure), 0, 0, 0, 0, 0]
	// 0006
	assert chunk.code[6..8] == [u8(OpCode.set_global), 0]

	// __new_array(0, 0, elem_size) -> globals[1]
	// 0008
	assert chunk.code[8..10] == [u8(OpCode.get_global), 0]
	// 0010
	assert chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0015
	assert chunk.code[15..20] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0020
	assert chunk.code[20..25] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0025
	assert chunk.code[25..27] == [u8(OpCode.call), 3]
	// 0027
	assert chunk.code[27..29] == [u8(OpCode.set_global), 1]

	// Tail: get_global(arr), pop, return
	// 0029
	assert chunk.code[29..31] == [u8(OpCode.get_global), 1]
	// 0031
	assert chunk.code[31..32] == [u8(OpCode.pop)]
	// 0032
	assert chunk.code[32..33] == [u8(OpCode.return)]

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
