import w.vm { OpCode, Value }
import w.asserts

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	mut av, acl, acf := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == 38

	// 0000
	assert acl.fun.chunk.code[0..3] == [u8(OpCode.closure), 0, 0]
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
	assert acl.fun.chunk.code[19..22] == [u8(OpCode.closure), 5, 0]
	// 0022
	assert acl.fun.chunk.code[22..23] == [u8(OpCode.member_set)]
	// 0023
	assert acl.fun.chunk.code[23..25] == [u8(OpCode.get_global), 1]
	// 0025
	assert acl.fun.chunk.code[25..27] == [u8(OpCode.constant), 6]
	// 0027
	assert acl.fun.chunk.code[27..28] == [u8(OpCode.member_get)]
	// 0028
	assert acl.fun.chunk.code[28..29] == [u8(OpCode.pop)]
	// 0029
	assert acl.fun.chunk.code[29..31] == [u8(OpCode.get_global), 1]
	// 0031
	assert acl.fun.chunk.code[31..33] == [u8(OpCode.constant), 7]
	// 0033
	assert acl.fun.chunk.code[33..34] == [u8(OpCode.member_get)]
	// 0034
	assert acl.fun.chunk.code[34..36] == [u8(OpCode.call), 0]
	// 0036
	assert acl.fun.chunk.code[36..37] == [u8(OpCode.pop)]
	// 0037
	assert acl.fun.chunk.code[37..38] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == 8

	asserts.call_and_run(mut av, acl, acf)!

	assert av.stack_last_popped() == Value(42)
	assert av.stack_pop() == Value(acl)
	assert av.stack_ip == 0
}
