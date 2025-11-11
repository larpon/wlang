import w.vm { OpCode, Struct, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field() {
	code := 'struct Struct{f1 int}; s :: Struct{}'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 11

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.struct), 1]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.set_global), 2]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(Struct.create(acl.fun.chunk.constants[0] as string,
		acl.fun.chunk.constants[1], acl.fun.chunk.constants[2]))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_init() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 11

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.struct), 1]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.set_global), 2]
	// 0010
	assert acl.fun.chunk.code[10..11] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 3

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(Struct.create(acl.fun.chunk.constants[0] as string,
		acl.fun.chunk.constants[1], acl.fun.chunk.constants[2]))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_two_fields_one_init() {
	code := 'struct Struct{f1 int f2 string}; s :: Struct{f1: 1}'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 15

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.constant), 3]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.constant), 4]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.struct), 2]
	// 0012
	assert acl.fun.chunk.code[12..14] == [u8(OpCode.set_global), 3]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 5

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(Struct.create(acl.fun.chunk.constants[0] as string,
		acl.fun.chunk.constants[1], acl.fun.chunk.constants[2], acl.fun.chunk.constants[3],
		acl.fun.chunk.constants[4]))
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_access() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s.f1'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 17

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.struct), 1]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.set_global), 2]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.get_global), 2]
	// 0012
	assert acl.fun.chunk.code[12..14] == [u8(OpCode.constant), 3]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.member)]
	// 0015
	assert acl.fun.chunk.code[15..16] == [u8(OpCode.pop)]
	// 0016
	assert acl.fun.chunk.code[16..17] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
