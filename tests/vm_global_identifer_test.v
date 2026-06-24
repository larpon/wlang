import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_last_popped_values_of_global_declared_idents() {
	code_and_result_last_pop := {
		'one := 1; one':                         m.make_value(1)
		'one := 1; two := 2; one + two':         m.make_value(3)
		'one := 1; two := one + one; one + two': m.make_value(3)
		'x :: 33; y :: 66; z := x + y; z':       m.make_value(99)
		'x :: 3; y := 7; y = x; y':              m.make_value(3)
		// TODO: verify that a correct error is given:
		// 'x :: 3; y :: 7; y = x; y': <error: can not assign to const value "y". Use `:=` to declare a variable mutable>
		// 'x = 33; y :: 66; z := x + y; z': <error: can not assign to undeclared variable. Use `:=` (mutable) or `::` (const) to declare a variable>
	}
	asserts.expect_last_popped_value(code_and_result_last_pop)!

	code_and_result_pop := {
		'x := 5 * 5; if x > 10 { y := x * 2; y }': m.make_value(50)
	}
	asserts.expect_last_popped_value(code_and_result_pop)!
}

fn test_chunk_state_of_two_mutable_global_idents() {
	code := 'one := 1; two := 2; one; two'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 25

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 13] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 16] == [u8(OpCode.set_global), 0, base + 1]
	// 0016
	assert acl.fun.chunk.code[offset + 16..offset + 19] == [u8(OpCode.get_global), 0, base]
	// 0019
	assert acl.fun.chunk.code[offset + 19..offset + 20] == [u8(OpCode.pop)]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 23] == [u8(OpCode.get_global), 0, base + 1]
	// 0023
	assert acl.fun.chunk.code[offset + 23..offset + 24] == [u8(OpCode.pop)]
	// 0024
	assert acl.fun.chunk.code[offset + 24..offset + 25] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 2
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)
	assert acl.fun.chunk.constants[const_offset + 1] == m.make_value(2)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(2)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_mutable_global_ident() {
	code := 'one := 1; one'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 13

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 11] == [u8(OpCode.get_global), 0, base]
	// 0011
	assert acl.fun.chunk.code[offset + 11..offset + 12] == [u8(OpCode.pop)]
	// 0012
	assert acl.fun.chunk.code[offset + 12..offset + 13] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(1)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_two_mutable_global_idents_with_tail_literal_expression() {
	code := 'one := 1; two := one; two'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 19

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 11] == [u8(OpCode.get_global), 0, base]
	// 0011
	assert acl.fun.chunk.code[offset + 11..offset + 14] == [u8(OpCode.set_global), 0, base + 1]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 17] == [u8(OpCode.get_global), 0, base + 1]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 18] == [u8(OpCode.pop)]
	// 0018
	assert acl.fun.chunk.code[offset + 18..offset + 19] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(1)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_two_mutable_global_idents_with_tail_expression() {
	code := 'one := 21; two := one; one + two'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 23

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 8] == [u8(OpCode.set_global), 0, base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 11] == [u8(OpCode.get_global), 0, base]
	// 0011
	assert acl.fun.chunk.code[offset + 11..offset + 14] == [u8(OpCode.set_global), 0, base + 1]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 17] == [u8(OpCode.get_global), 0, base]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 20] == [u8(OpCode.get_global), 0, base + 1]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.add)]
	// 0021
	assert acl.fun.chunk.code[offset + 21..offset + 22] == [u8(OpCode.pop)]
	// 0022
	assert acl.fun.chunk.code[offset + 22..offset + 23] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 1
	assert acl.fun.chunk.constants[const_offset + 0] == m.make_value(21)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(42)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
