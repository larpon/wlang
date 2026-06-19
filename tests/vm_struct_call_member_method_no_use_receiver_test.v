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

	assert acl.fun.chunk.code.len == offset + 49

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 1] == [u8(OpCode.closure)]
	// 0006
	assert acl.fun.chunk.code[offset + 6..offset + 9] == [u8(OpCode.set_global), 0,
		asserts.c_user_globals_base]
	// 0009
	assert acl.fun.chunk.code[offset + 9..offset + 14] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0014
	assert acl.fun.chunk.code[offset + 14..offset + 19] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0019
	assert acl.fun.chunk.code[offset + 19..offset + 24] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0024
	assert acl.fun.chunk.code[offset + 24..offset + 26] == [u8(OpCode.struct), 1]
	// 0026
	assert acl.fun.chunk.code[offset + 26..offset + 29] == [u8(OpCode.set_global), 0,
		asserts.c_user_globals_base + 1]
	// 0029
	assert acl.fun.chunk.code[offset + 29..offset + 32] == [u8(OpCode.get_global), 0,
		asserts.c_user_globals_base + 1]
	// 0032
	assert acl.fun.chunk.code[offset + 32..offset + 37] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0037
	assert acl.fun.chunk.code[offset + 37..offset + 38] == [u8(OpCode.member_get)]
	// 0038
	assert acl.fun.chunk.code[offset + 38..offset + 39] == [u8(OpCode.pop)]
	// 0039
	assert acl.fun.chunk.code[offset + 39..offset + 42] == [u8(OpCode.get_global), 0,
		asserts.c_user_globals_base]
	// 0042
	assert acl.fun.chunk.code[offset + 42..offset + 45] == [u8(OpCode.get_global), 0,
		asserts.c_user_globals_base + 1]
	// 0045
	assert acl.fun.chunk.code[offset + 45..offset + 47] == [u8(OpCode.call), 1]
	// 0047
	assert acl.fun.chunk.code[offset + 47..offset + 48] == [u8(OpCode.pop)]
	// 0048
	assert acl.fun.chunk.code[offset + 48..offset + 49] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 5

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(42)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
