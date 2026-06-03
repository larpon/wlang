import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 44

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.closure)]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 8] == [u8(OpCode.set_global), asserts.c_user_globals_base]
	// 0008
	assert acl.fun.chunk.code[offset + 8..offset + 13] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0013
	assert acl.fun.chunk.code[offset + 13..offset + 18] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0018
	assert acl.fun.chunk.code[offset + 18..offset + 23] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0023
	assert acl.fun.chunk.code[offset + 23..offset + 25] == [u8(OpCode.struct), 1]
	// 0025
	assert acl.fun.chunk.code[offset + 25..offset + 27] == [u8(OpCode.set_global),
		asserts.c_user_globals_base + 1]
	// 0027
	assert acl.fun.chunk.code[offset + 27..offset + 29] == [u8(OpCode.get_global),
		asserts.c_user_globals_base + 1]
	// 0029
	assert acl.fun.chunk.code[offset + 29..offset + 34] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0034
	assert acl.fun.chunk.code[offset + 34..offset + 35] == [u8(OpCode.member_get)]
	// 0035
	assert acl.fun.chunk.code[offset + 35..offset + 36] == [u8(OpCode.pop)]
	// 0036
	assert acl.fun.chunk.code[offset + 36..offset + 38] == [u8(OpCode.get_global),
		asserts.c_user_globals_base]
	// 0038
	assert acl.fun.chunk.code[offset + 38..offset + 40] == [u8(OpCode.get_global),
		asserts.c_user_globals_base + 1]
	// 0040
	assert acl.fun.chunk.code[offset + 40..offset + 42] == [u8(OpCode.call), 1]
	// 0042
	assert acl.fun.chunk.code[offset + 42..offset + 43] == [u8(OpCode.pop)]
	// 0043
	assert acl.fun.chunk.code[offset + 43..offset + 44] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 5

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(42)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
