import w
import w.bytecode { OpCode, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 42

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.closure)]
	// 0003
	assert acl.fun.chunk.code[3..5] == [u8(OpCode.set_global), 0]
	// 0005
	assert acl.fun.chunk.code[5..7] == [u8(OpCode.constant), 1]
	// 0007
	assert acl.fun.chunk.code[7..9] == [u8(OpCode.constant), 2]
	// 0009
	assert acl.fun.chunk.code[9..11] == [u8(OpCode.constant), 3]
	// 0011
	assert acl.fun.chunk.code[11..13] == [u8(OpCode.struct), 1]
	// 0013
	assert acl.fun.chunk.code[13..15] == [u8(OpCode.set_global), 1]
	// 0015
	assert acl.fun.chunk.code[15..17] == [u8(OpCode.get_global), 1]
	// 0017
	assert acl.fun.chunk.code[17..19] == [u8(OpCode.constant), 4]
	// 0019
	assert acl.fun.chunk.code[19..21] == [u8(OpCode.constant), 5]
	// 0021
	assert acl.fun.chunk.code[21..23] == [u8(OpCode.member_set), u8(w.MemberType.method)]
	// 0023
	assert acl.fun.chunk.code[23..25] == [u8(OpCode.get_global), 1]
	// 0025
	assert acl.fun.chunk.code[25..27] == [u8(OpCode.constant), 6]
	// 0027
	assert acl.fun.chunk.code[27..29] == [u8(OpCode.member_get), u8(w.MemberType.field)]
	// 0029
	assert acl.fun.chunk.code[29..30] == [u8(OpCode.pop)]
	// 0030
	assert acl.fun.chunk.code[30..32] == [u8(OpCode.get_global), 1]
	// 0032
	assert acl.fun.chunk.code[32..34] == [u8(OpCode.constant), 7]
	// 0034
	assert acl.fun.chunk.code[34..36] == [u8(OpCode.member_get), u8(w.MemberType.method)]
	// 0036
	assert acl.fun.chunk.code[36..38] == [u8(OpCode.get_global), 1]
	// 0038
	assert acl.fun.chunk.code[38..40] == [u8(OpCode.call), 1]
	// 0040
	assert acl.fun.chunk.code[40..41] == [u8(OpCode.pop)]
	// 0041
	assert acl.fun.chunk.code[41..42] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 8

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(42)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
