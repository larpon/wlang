import w.bytecode { OpCode, Struct }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_with_one_field() {
	code := 'struct Struct{f1 int}; s :: Struct{}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 21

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
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 3

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Struct.create(acl.fun.chunk.constants[
		const_offset + 0].wstring_to_vstring(), acl.fun.chunk.constants[const_offset + 1],
		acl.fun.chunk.constants[const_offset + 2]))
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_init() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)
	base := asserts.user_globals_offset(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert acl.fun.chunk.code.len == offset + 21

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
	assert acl.fun.chunk.code[offset + 20..offset + 21] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 3

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Struct.create(acl.fun.chunk.constants[
		const_offset + 0].wstring_to_vstring(), acl.fun.chunk.constants[const_offset + 1],
		acl.fun.chunk.constants[const_offset + 2]))
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_two_fields_one_init() {
	code := 'struct Struct{f1 int f2 string}; s :: Struct{f1: 1}'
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
	assert acl.fun.chunk.code[offset + 15..offset + 20] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 3)]
	// 0020
	assert acl.fun.chunk.code[offset + 20..offset + 25] == [u8(OpCode.constant), 0, 0, 0,
		u8(const_offset + 4)]
	// 0025
	assert acl.fun.chunk.code[offset + 25..offset + 27] == [u8(OpCode.struct), 2]
	// 0027
	assert acl.fun.chunk.code[offset + 27..offset + 30] == [u8(OpCode.set_global), 0, base]
	// 0030
	assert acl.fun.chunk.code[offset + 30..offset + 31] == [u8(OpCode.return)]

	assert acl.fun.chunk.constants.len == const_offset + 5

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == av.make_value(Struct.create(acl.fun.chunk.constants[
		const_offset + 0].wstring_to_vstring(), acl.fun.chunk.constants[const_offset + 1],
		acl.fun.chunk.constants[const_offset + 2], acl.fun.chunk.constants[const_offset + 3],
		acl.fun.chunk.constants[const_offset + 4]))
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
