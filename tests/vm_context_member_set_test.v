import w.bytecode
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_context_member_set() {
	code := 'context.user_index = 42; context.user_index'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	offset := asserts.context_init_offset(acl.fun.chunk)
	assert offset > 0, 'context init should be present'

	assert asserts.op_names(acl.fun.chunk, offset) == ['get_context', 'constant', 'store',
		'get_context', 'load', 'pop', 'return']

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(42)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
