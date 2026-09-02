import w.bytecode
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_struct_with_one_field_one_method_no_receiver_use() {
	code := 'struct Struct{f1 int}; fn (s Struct) m1() int { return 42 }; st :: Struct{}; st.f1; st.m1()'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	assert asserts.op_names(acl.fun.chunk, offset) == ['closure', 'set_global', 'global_addr',
		'zero', 'frame_addr', 'dup', 'constant', 'store', 'load', 'store', 'global_addr', 'load',
		'load', 'pop', 'get_global', 'global_addr', 'load', 'call', 'pop', 'return']

	assert acl.fun.chunk.constants.len == const_offset + 2

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(42)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
