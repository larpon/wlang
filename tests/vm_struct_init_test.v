import w.bytecode { OpCode, Struct, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field() {
	code := 'struct Struct{f1 int}; s :: Struct{}'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 20

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.struct), 1]
	// 0017
	assert acl.fun.chunk.code[17..19] == [u8(OpCode.set_global), 0]
	// 0019
	assert acl.fun.chunk.code[19..20] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(Struct.create(acl.fun.chunk.constants[0].wstring_to_vstring(),
		acl.fun.chunk.constants[1], acl.fun.chunk.constants[2]))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_init() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 20

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.struct), 1]
	// 0017
	assert acl.fun.chunk.code[17..19] == [u8(OpCode.set_global), 0]
	// 0019
	assert acl.fun.chunk.code[19..20] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(Struct.create(acl.fun.chunk.constants[0].wstring_to_vstring(),
		acl.fun.chunk.constants[1], acl.fun.chunk.constants[2]))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_two_fields_one_init() {
	code := 'struct Struct{f1 int f2 string}; s :: Struct{f1: 1}'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 30

	// 0000
	assert acl.fun.chunk.code[0..5] == [u8(OpCode.constant), 0, 0, 0, 0]
	// 0005
	assert acl.fun.chunk.code[5..10] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0010
	assert acl.fun.chunk.code[10..15] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0015
	assert acl.fun.chunk.code[15..20] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0020
	assert acl.fun.chunk.code[20..25] == [u8(OpCode.constant), 0, 0, 0, 4]
	// 0025
	assert acl.fun.chunk.code[25..27] == [u8(OpCode.struct), 2]
	// 0027
	assert acl.fun.chunk.code[27..29] == [u8(OpCode.set_global), 0]
	// 0029
	assert acl.fun.chunk.code[29..30] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 5

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(Struct.create(acl.fun.chunk.constants[0].wstring_to_vstring(),
		acl.fun.chunk.constants[1], acl.fun.chunk.constants[2], acl.fun.chunk.constants[3],
		acl.fun.chunk.constants[4]))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
