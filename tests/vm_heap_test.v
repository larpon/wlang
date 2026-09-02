import w.asserts

fn test_no_heap_leaks_after_array_push() {
	code := 'a := [1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.data_ip == 0, 'expected the frame data stack to be unwound, got ${av.data_ip}'
}

fn test_no_heap_leaks_after_array_push_in_fn() {
	code := 'fn main() { a := [1, 2, 3]; println(a) }'
	mut av, acl, facts := asserts.compile_code(code)!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.data_ip == 0, 'expected the frame data stack to be unwound, got ${av.data_ip}'
}

fn test_no_heap_leaks_after_multiple_array_ops() {
	code := 'a := []int{}; a << 1; a << 2; a << 3; a.pop(); a << 4'
	mut av, acl, facts := asserts.compile_code(code)!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.data_ip == 0, 'expected the frame data stack to be unwound, got ${av.data_ip}'
}

fn test_frame_data_is_unwound_before_and_after_execution() {
	code := 'a := [1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!
	assert av.data_ip == 0, 'expected the frame data stack to be unwound before execution'
	asserts.call_and_run(mut av, acl, facts)!
	assert av.data_ip == 0, 'expected the frame data stack to be unwound, got ${av.data_ip}'
}
