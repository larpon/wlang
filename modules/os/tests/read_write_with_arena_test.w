$import os
$import mem

fn test_read_write_with_arena() {
	arena := mem.make_arena(cap: 1 << 20)
	a :: arena.allocator()

	root :: @code.root
	self :: os.join_path_single(root, 'read_write_with_arena_test.w', a)

	text := os.read_file(self, a) or { panic('read_file failed: ${err.msg()}') }
	assert text.len > 0

	tmp :: os.w_tmp_dir(a)
	out :: os.join_path_single(tmp, 'w_os_arena_copy.w', a)

	os.write_file(out, text, a) or { panic('write_file failed: ${err.msg()}') }
	back := os.read_file(out, a) or { panic('read back failed: ${err.msg()}') }
	assert back == text

	arena.free()
}
