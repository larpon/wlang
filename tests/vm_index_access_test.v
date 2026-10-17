import w
import w.bytecode
import w.vm
import w.asserts

const m = &vm.Memory{}

// assert_tail checks that the last `expected.len` bytes of `code` match `expected`.
fn assert_tail(code []u8, expected []u8) {
	start := code.len - expected.len
	assert start >= 0, 'code (${code.len} bytes) shorter than expected tail (${expected.len} bytes)'
	assert code[start..] == expected, 'tail mismatch at offset ${start}: got ${code[start..]} expected ${expected}'
}

// assert_array_push_pattern checks that a push call pattern exists for the given
// element constant index and temp global index, starting at `offset` in `code`.
fn test_chunk_state_of_index_expression_on_array_init() ! {
	code := '[1, 2, 3][1 + 1]'
	mut av, acl, facts := asserts.compile_code(code)!

	offset := asserts.context_init_offset(acl.fun.chunk)
	const_offset := asserts.context_init_constants_count(acl.fun.chunk)

	// av.disassemble('${@FN} ==\n== ${code}', acl.fun.chunk)

	chunk := acl.fun.chunk
	assert asserts.op_names(chunk, offset) == ['global_addr', 'get_global', 'constant', 'constant',
		'constant', 'constant', 'call', 'store', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'constant', 'store', 'get_global',
		'global_addr', 'global_addr', 'call', 'pop', 'global_addr', 'load', 'constant', 'constant',
		'add', 'array_index', 'load', 'pop', 'return']
	assert chunk.constants.len == const_offset + 9

	// Injected builtin/module declarations occupy [0, builtin_end).
	// The exact layout is an implementation detail (varies with which builtins/consts are included).
	// assert only that the marker exists and precedes the user code.
	assert asserts.builtin_end_offset(chunk) > 0
	assert asserts.builtin_end_offset(chunk) <= offset

	// 0018 (elem_type arg to __new_array)

	assert chunk.constants[const_offset + 4] == m.make_value(1)
	assert chunk.constants[const_offset + 5] == m.make_value(2)
	assert chunk.constants[const_offset + 6] == m.make_value(3)
	assert chunk.constants[const_offset + 7] == m.make_value(1)
	assert chunk.constants[const_offset + 8] == m.make_value(1)

	asserts.call_and_run(mut av, acl, facts)!

	assert av.stack_last_popped() == m.make_value(3)
	assert av.stack_pop() == av.make_value(acl)
	assert av.stack_ip == 0
}

fn test_index_expression_on_map_init() {
	mut av, acl, facts := asserts.compile_code('#{1: 2}[2 - 1]')!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.stack_last_popped() == m.make_value(2)
}
