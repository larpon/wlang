import w
import w.bytecode { OpCode, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field_access() {
	code := 'struct Struct{f1 int}; s :: Struct{}; s.f1 = 1; s.f1'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 28

	// 0000
	assert acl.fun.chunk.code[0..2] == [u8(OpCode.constant), 0]
	// 0002
	assert acl.fun.chunk.code[2..4] == [u8(OpCode.constant), 1]
	// 0004
	assert acl.fun.chunk.code[4..6] == [u8(OpCode.constant), 2]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.struct), 1]
	// 0008
	assert acl.fun.chunk.code[8..10] == [u8(OpCode.set_global), 0]
	// 0010
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.get_global), 0]
	// 0012
	assert acl.fun.chunk.code[12..14] == [u8(OpCode.constant), 3]
	// 0014
	assert acl.fun.chunk.code[14..16] == [u8(OpCode.constant), 4]
	// 0016
	assert acl.fun.chunk.code[16..18] == [u8(OpCode.member_set), u8(w.MemberType.field)]
	// 0018
	assert acl.fun.chunk.code[18..19] == [u8(OpCode.nil)]
	// 0019
	assert acl.fun.chunk.code[19..20] == [u8(OpCode.pop)]
	// 0020
	assert acl.fun.chunk.code[20..22] == [u8(OpCode.get_global), 0]
	// 0022
	assert acl.fun.chunk.code[22..24] == [u8(OpCode.constant), 5]
	// 0024
	assert acl.fun.chunk.code[24..26] == [u8(OpCode.member_get), u8(w.MemberType.field)]
	// 0026
	assert acl.fun.chunk.code[26..27] == [u8(OpCode.pop)]
	// 0027
	assert acl.fun.chunk.code[27..28] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 6

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(1)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
