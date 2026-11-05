$import os

fn test_write_file_array() {
	a := context.temp_allocator

	tmp :: os.w_tmp_dir(a)
	// NOTE: PID to avoid parallel test suite errors...
	pid :: os.getpid()

	bytes_path :: os.join_path_single(tmp, 'w_os_write_file_array_u8_${pid}'@(a), a)
	os.write_file_array(bytes_path, [u8(0x41), 0x00, 0x42], a) or {
		panic('write_file_array failed: ${err.msg()}')
	}
	back_bytes :: os.read_bytes(bytes_path, a) or { panic('read_bytes failed: ${err.msg()}') }
	assert back_bytes.len == 3
	assert back_bytes[0] == 0x41
	assert back_bytes[1] == 0x00
	assert back_bytes[2] == 0x42

	// all elements bytes should be written
	words_path :: os.join_path_single(tmp, 'w_os_write_file_array_u32_${pid}'@(a), a)
	os.write_file_array(words_path, [u32(0x04030201), 0x08070605], a) or {
		panic('write_file_array failed: ${err.msg()}')
	}
	back_words :: os.read_bytes(words_path, a) or { panic('read_bytes failed: ${err.msg()}') }
	assert back_words.len == 8
	assert back_words[0] == 0x01
	assert back_words[7] == 0x08

	// empty array truncates existing file
	os.write_file_array(bytes_path, []u8{}, a) or { panic('write_file_array failed: ${err.msg()}') }
	empty :: os.read_bytes(bytes_path, a) or { panic('read_bytes failed: ${err.msg()}') }
	assert empty.len == 0

	os.rm(bytes_path, a) or { panic('rm failed: ${err.msg()}') }
	os.rm(words_path, a) or { panic('rm failed: ${err.msg()}') }
}
