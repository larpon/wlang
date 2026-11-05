$import os

fn test_read_write_files() {
	a := context.@allocator

	root :: @code.root
	self :: os.join_path_single(root, 'read_write_files_test.w', a)

	text := os.read_file(self, a) or { panic('read_file failed: ${err.msg()}') }
	assert text.len > 0
	assert text.starts_with('$import os')

	bytes := os.read_bytes(self, a) or { panic('read_bytes failed: ${err.msg()}') }
	assert bytes.len == int(text.len)
	assert bytes[0] == u8(36) // '$'

	tmp :: os.w_tmp_dir(a)
	assert tmp.len > 0
	assert os.is_dir(tmp, a)

	// NOTE: use PID to make files unique per process to avoid parallel test suite errors...
	pid :: os.getpid()
	out_txt :: os.join_path_single(tmp, 'w_os_rw_copy_${pid}.w'@(a), a)
	os.write_file(out_txt, text, a) or { panic('write_file failed: ${err.msg()}') }
	back :: os.read_file(out_txt, a) or { panic('read back failed: ${err.msg()}') }
	assert back.len == text.len
	assert back == text
	assert u64(text.len) == os.file_size(out_txt, a)

	out_bin :: os.join_path_single(tmp, 'w_os_rw_copy_${pid}.bin'@(a), a)
	os.write_bytes(out_bin, bytes, a) or { panic('write_bytes failed: ${err.msg()}') }
	back_bytes :: os.read_bytes(out_bin, a) or { panic('read bytes back failed: ${err.msg()}') }
	assert back_bytes.len == bytes.len
	assert back_bytes[0] == bytes[0]
	assert back_bytes[back_bytes.len - 1] == bytes[bytes.len - 1]

	td :: os.temp_dir(a)
	assert td.len > 0
	uid :: os.getuid()
	assert uid >= 0
	assert pid > 0

	os.rm(out_txt, a) or { panic('rm failed: ${err.msg()}') }
	os.rm(out_bin, a) or { panic('rm failed: ${err.msg()}') }
	assert !os.exists(out_txt, a)
	assert !os.exists(out_bin, a)
}
