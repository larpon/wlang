import w.bytecode { OpCode, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 44

	// 0000
	assert acl.fun.chunk.code[0..1] == [u8(OpCode.closure)]
	// 0006
	assert acl.fun.chunk.code[6..8] == [u8(OpCode.set_global), 0]
	// 0008
	assert acl.fun.chunk.code[8..13] == [u8(OpCode.constant), 0, 0, 0, 1]
	// 0013
	assert acl.fun.chunk.code[13..18] == [u8(OpCode.constant), 0, 0, 0, 2]
	// 0018
	assert acl.fun.chunk.code[18..23] == [u8(OpCode.constant), 0, 0, 0, 3]
	// 0023
	assert acl.fun.chunk.code[23..25] == [u8(OpCode.struct), 1]
	// 0025
	assert acl.fun.chunk.code[25..27] == [u8(OpCode.set_global), 1]
	// 0027
	assert acl.fun.chunk.code[27..29] == [u8(OpCode.get_global), 1]
	// 0029
	assert acl.fun.chunk.code[29..34] == [u8(OpCode.constant), 0, 0, 0, 4]
	// 0034
	assert acl.fun.chunk.code[34..35] == [u8(OpCode.member_get)]
	// 0035
	assert acl.fun.chunk.code[35..36] == [u8(OpCode.pop)]
	// 0036
	assert acl.fun.chunk.code[36..38] == [u8(OpCode.get_global), 0]
	// 0038
	assert acl.fun.chunk.code[38..40] == [u8(OpCode.get_global), 1]
	// 0040
	assert acl.fun.chunk.code[40..42] == [u8(OpCode.call), 1]
	// 0042
	assert acl.fun.chunk.code[42..43] == [u8(OpCode.pop)]
	// 0043
	assert acl.fun.chunk.code[43..44] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 5

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == Value(42)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
