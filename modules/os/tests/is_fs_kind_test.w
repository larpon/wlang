$import os

fn test_regular_file_and_directory() ! {
	a := context.@allocator
	root :: os.join_path_single(os.w_tmp_dir(a), 'w_os_fs_file_${os.getpid()}'@(a), a)
	os.mkdir_all(root, allocator: a)!
	file :: os.join_path_single(root, 'one.txt', a)
	os.write_file(file, 'one', a)!

	assert os.is_fs_kind(file, .regular, a)
	assert !os.is_fs_kind(file, .directory, a)
	assert os.is_fs_kind(root, .directory, a)
	assert !os.is_fs_kind(root, .regular, a)
	assert !os.is_fs_kind(os.join_path_single(root, 'missing', a), .regular, a)

	$if !@os.windows {
		link :: os.join_path_single(root, 'link', a)
		fifo :: os.join_path_single(root, 'fifo', a)
		os.symlink('one.txt', link, a)!
		assert os.execute('mkfifo ${fifo}'@(a), a).exit_code == 0
		assert os.is_fs_kind(link, .symlink, a)
		assert os.is_fs_kind(link, .regular, a)
		assert !os.is_fs_kind(file, .symlink, a)
		assert os.is_fs_kind(fifo, .fifo, a)
		assert !os.is_fs_kind(fifo, .regular, a)
		assert !os.is_fs_kind(fifo, .socket, a)
		assert os.is_fs_kind('/dev/null', .char_device, a)
		assert !os.is_fs_kind('/dev/null', .block_device, a)
	}
	os.rmdir_all(root, a)!
}

fn test_symlink() ! {
	a := context.@allocator
	root :: os.join_path_single(os.w_tmp_dir(a), 'w_os_symlink_${os.getpid()}'@(a), a)
	os.mkdir_all(root, allocator: a)!
	file :: os.join_path_single(root, 'one.txt', a)
	link :: os.join_path_single(root, 'link', a)
	os.write_file(file, 'one', a)!

	os.symlink(file, link, a)!
	assert os.is_link(link, a)
	text := os.read_file(link, a)!
	assert text == 'one'
	a.free(text.str)
	// existing links should not be not replaced
	os.symlink(file, link, a) or {
		os.rmdir_all(root, a)!
		return
	}
	assert false, 'symlink replaced an existing link'
}
