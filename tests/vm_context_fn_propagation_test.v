import w.bytecode { Fn }
import w.asserts
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_context_in_fn() {
	code := 'fn foo() int { return context.user_index }; context.user_index = 7; foo()'
	mut av, acl, facts := asserts.compile_code(code)!

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	offset := asserts.context_init_offset(acl.fun.chunk)
	assert offset > 0, 'context init should be present'

	assert asserts.op_names(acl.fun.chunk, offset) == ['closure', 'set_global', 'get_context',
		'constant', 'store', 'get_global', 'call', 'pop', 'return']

	// NOTE: `foo`'s index in the constants pool depends on `struct context`'s field count
	// and on other Fn constants (e.g. `mem.default_allocator`) that the context init pulls in.
	mut bf := Fn{}
	for c in acl.fun.chunk.constants {
		if c.type == .fn && c.as_fn().name == 'foo' {
			bf = c.as_fn()
			break
		}
	}
	assert bf.name == 'foo'
	// `return context.user_index` reads the field out of the frame's own `context`
	assert asserts.op_names(bf.chunk, 0) == ['get_context', 'load', 'return_value']

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(7)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
