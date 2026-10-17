import w
import w.asserts
import w.bytecode
import w.vm

const m = &vm.Memory{}

fn test_chunk_state_of_array_init_expression() ! {
	code := '[1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk

	assert asserts.op_names(chunk, offset) == ['global_addr', 'get_global', 'constant', 'constant',
		'constant', 'constant', 'call', 'store', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'load', 'pop', 'return']
	assert chunk.constants.len == const_offset + 7

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0018 (elem_type arg to __new_array)

	assert chunk.constants[const_offset + 0] == m.make_value(0)
	assert chunk.constants[const_offset + 1] == m.make_value(3)
	assert chunk.constants[const_offset + 4] == m.make_value(1)
	assert chunk.constants[const_offset + 5] == m.make_value(2)
	assert chunk.constants[const_offset + 6] == m.make_value(3)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[1, 2, 3]')!) == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_expressions_in_array_init_expression() ! {
	code := '[1 + 2, 3 - 4, 5 * 6]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert asserts.op_names(chunk, offset) == ['global_addr', 'get_global', 'constant', 'constant',
		'constant', 'constant', 'call', 'store', 'global_addr', 'constant', 'constant', 'add',
		'store', 'get_global', 'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant',
		'constant', 'subtract', 'store', 'get_global', 'global_addr', 'global_addr', 'call', 'pop',
		'global_addr', 'constant', 'constant', 'multiply', 'store', 'get_global', 'global_addr',
		'global_addr', 'call', 'pop', 'global_addr', 'load', 'pop', 'return']
	assert chunk.constants.len == const_offset + 10

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0018 (elem_type arg to __new_array)

	assert chunk.constants[const_offset + 4] == m.make_value(1)
	assert chunk.constants[const_offset + 5] == m.make_value(2)
	assert chunk.constants[const_offset + 6] == m.make_value(3)
	assert chunk.constants[const_offset + 7] == m.make_value(4)
	assert chunk.constants[const_offset + 8] == m.make_value(5)
	assert chunk.constants[const_offset + 9] == m.make_value(6)

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[3, -1, 30]')!) == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_chunk_state_of_empty_array_init_expression() ! {
	code := '[]int{}'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk

	assert asserts.op_names(chunk, offset) == ['global_addr', 'get_global', 'constant', 'constant',
		'constant', 'constant', 'call', 'store', 'global_addr', 'load', 'pop', 'return']
	assert chunk.constants.len == const_offset + 4

	assert chunk.constants[const_offset + 0] == m.make_value(0) // len
	assert chunk.constants[const_offset + 1] == m.make_value(0) // cap

	asserts.call_and_run(mut av, acl, facts)!

	// TODO:figure out how pointer comparison should work in W.
	// assert av.stack_last_popped().eq(asserts.make_array_value('[]int{}')!) == m.make_value(true)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}
