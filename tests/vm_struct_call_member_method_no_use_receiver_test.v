import w
import w.vm { OpCode, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 38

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
	assert acl.fun.chunk.code[10..12] == [u8(OpCode.get_local), 0]
	// 0012
	assert acl.fun.chunk.code[12..14] == [u8(OpCode.constant), 3]
	// 0014
	assert acl.fun.chunk.code[14..15] == [u8(OpCode.closure)]
	// 0017
	assert acl.fun.chunk.code[17..19] == [u8(OpCode.member_set), u8(w.MemberType.method)]
	// 0019
	assert acl.fun.chunk.code[19..21] == [u8(OpCode.get_global), 0]
	// 0021
	assert acl.fun.chunk.code[21..23] == [u8(OpCode.constant), 5]
	// 0023
	assert acl.fun.chunk.code[23..25] == [u8(OpCode.member_get), u8(w.MemberType.field)]
	// 0025
	assert acl.fun.chunk.code[25..26] == [u8(OpCode.pop)]
	// 0026
	assert acl.fun.chunk.code[26..28] == [u8(OpCode.get_global), 0]
	// 0028
	assert acl.fun.chunk.code[28..30] == [u8(OpCode.constant), 6]
	// 0030
	assert acl.fun.chunk.code[30..32] == [u8(OpCode.member_get), u8(w.MemberType.method)]
	// 0032
	assert acl.fun.chunk.code[32..34] == [u8(OpCode.get_global), 0]
	// 0034
	assert acl.fun.chunk.code[34..36] == [u8(OpCode.call), 1]
	// 0036
	assert acl.fun.chunk.code[36..37] == [u8(OpCode.pop)]
	// 0037
	assert acl.fun.chunk.code[37..38] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 7

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(42)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
