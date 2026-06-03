import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_member_get_access() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s.f1'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 29

	// 0000
	assert acl.fun.chunk.code[offset + 0..offset + 5] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 0)]
	// 0005
	assert acl.fun.chunk.code[offset + 5..offset + 10] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 1)]
	// 0010
	assert acl.fun.chunk.code[offset + 10..offset + 15] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 2)]
	// 0015
	assert acl.fun.chunk.code[offset + 15..offset + 17] == [u8(OpCode.struct), 1]
	// 0017
	assert acl.fun.chunk.code[offset + 17..offset + 19] == [u8(OpCode.set_global),
		asserts.c_user_globals_base]
	// 0019
	assert acl.fun.chunk.code[offset + 19..offset + 21] == [u8(OpCode.get_global),
		asserts.c_user_globals_base]
	// 0021
	assert acl.fun.chunk.code[offset + 21..offset + 26] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0026
	assert acl.fun.chunk.code[offset + 26..offset + 27] == [u8(OpCode.member_get)]
	// 0027
	assert acl.fun.chunk.code[offset + 27..offset + 28] == [u8(OpCode.pop)]
	// 0028
	assert acl.fun.chunk.code[offset + 28..offset + 29] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 4

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(1)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
