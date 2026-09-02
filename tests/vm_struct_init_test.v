import w.bytecode
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_with_one_field() {
	code := 'struct Struct{f1 int}; s :: Struct{}; s'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['global_addr', 'zero', 'frame_addr', 'dup',
		'constant', 'store', 'load', 'store', 'global_addr', 'load', 'pop', 'return']

	assert acl.fun.chunk.constants.len == const_offset + 1

	asserts.call_and_run(mut av, acl, facts)!

	assert av.format_value(av.stack_last_popped()) == 'Struct{f1: 0}'
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_one_field_one_init() {
	code := 'struct Struct{f1 int}; s :: Struct{f1: 1}; s'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['global_addr', 'zero', 'frame_addr', 'dup',
		'constant', 'store', 'load', 'store', 'global_addr', 'load', 'pop', 'return']

	assert acl.fun.chunk.constants.len == const_offset + 1

	asserts.call_and_run(mut av, acl, facts)!

	assert av.format_value(av.stack_last_popped()) == 'Struct{f1: 1}'
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_struct_with_two_fields_one_init() {
	code := 'struct Struct{f1 int f2 string}; s :: Struct{f1: 1}; s'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['global_addr', 'zero', 'frame_addr', 'dup',
		'constant', 'store', 'dup', 'field', 'constant', 'store', 'load', 'store', 'global_addr',
		'load', 'pop', 'return']

	assert acl.fun.chunk.constants.len == const_offset + 2

	asserts.call_and_run(mut av, acl, facts)!

	assert av.format_value(av.stack_last_popped()) == 'Struct{f1: 1, f2: }'
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
