import w.bytecode { OpCode, Value }
import w.asserts

fn test_chunk_state_of_struct_member_get_access() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s.f1'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 29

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
	assert acl.fun.chunk.code[19..21] == [u8(OpCode.get_global), 0]
	// 0021
	assert acl.fun.chunk.code[21..26] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0026
	assert acl.fun.chunk.code[26..27] == [u8(OpCode.member_get)]
	// 0027
	assert acl.fun.chunk.code[27..28] == [u8(OpCode.pop)]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 4

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
