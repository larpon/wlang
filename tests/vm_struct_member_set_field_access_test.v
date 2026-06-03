import w.bytecode { OpCode }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_with_one_field_access() {
	code := 'struct Struct{f1 int}; s :: Struct{}; s.f1 = 1; s.f1'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 42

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
	assert acl.fun.chunk.code[offset + 26..offset + 31] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0031
	assert acl.fun.chunk.code[offset + 31..offset + 32] == [u8(OpCode.member_set)]
	// 0032
	assert acl.fun.chunk.code[offset + 32..offset + 34] == [u8(OpCode.get_global),
		asserts.c_user_globals_base]
	// 0034
	assert acl.fun.chunk.code[offset + 34..offset + 39] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 5)]
	// 0039
	assert acl.fun.chunk.code[offset + 39..offset + 40] == [u8(OpCode.member_get)]
	// 0040
	assert acl.fun.chunk.code[offset + 40..offset + 41] == [u8(OpCode.pop)]
	// 0041
	assert acl.fun.chunk.code[offset + 41..offset + 42] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 6

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(1)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
