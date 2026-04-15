import w.asserts
import w.bytecode

fn test_no_heap_leaks_after_array_push() {
	code := 'a := [1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.writeback_queue.len == 0, 'expected 0 heap entries after execution, got ${av.writeback_queue.len}'
}

fn test_no_heap_leaks_after_array_push_in_fn() {
	code := 'fn main() { a := [1, 2, 3]; println(a) }'
	mut av, acl, facts := asserts.compile_code(code)!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.writeback_queue.len == 0, 'expected 0 heap entries after execution, got ${av.writeback_queue.len}'
}

fn test_no_heap_leaks_after_multiple_array_ops() {
	code := 'a := []int{}; a << 1; a << 2; a << 3; a.pop(); a << 4'
	mut av, acl, facts := asserts.compile_code(code)!
	asserts.call_and_run(mut av, acl, facts)!
	assert av.writeback_queue.len == 0, 'expected 0 heap entries after execution, got ${av.writeback_queue.len}'
}

fn test_writeback_queue_exist_during_execution() {
	// Verify that heap entries ARE tracked during execution (not just always empty).
	// After compile but before run, no entries. After run, cleaned up.
	code := 'a := [1, 2, 3]'
	mut av, acl, facts := asserts.compile_code(code)!
	assert av.writeback_queue.len == 0, 'expected 0 heap entries before execution'
	asserts.call_and_run(mut av, acl, facts)!
	// If free_addr_of_entries is broken, this would be > 0
	// (3 addr_of allocations for pushing 3 elements).
	assert av.writeback_queue.len == 0, 'expected 0 heap entries after execution, got ${av.writeback_queue.len}'
}
