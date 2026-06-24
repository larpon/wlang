import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_member_get_access() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s.f1'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 31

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
	assert acl.fun.chunk.code[offset + 17..offset + 20] == [u8(OpCode.set_global), 0, base]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 23] == [u8(OpCode.get_global), 0, base]
	// 0023
	assert acl.fun.chunk.code[offset + 23..offset + 28] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0028
	assert acl.fun.chunk.code[offset + 28..offset + 29] == [u8(OpCode.member_get)]
	// 0029
	assert acl.fun.chunk.code[offset + 29..offset + 30] == [u8(OpCode.pop)]
	// 0030
	assert acl.fun.chunk.code[offset + 30..offset + 31] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 4

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(1)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
