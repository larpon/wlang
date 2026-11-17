$import os

tfolder := ''

fn testsuite_begin() {
	a :: context.@allocator
	// TODO: add PID option to w_tmp_dir ??
	// NOTE: a folder per process since `wlang test` run on several backends at the same time...
	tfolder = os.join_path(os.w_tmp_dir(a), 'os_walk_tests_${os.getpid()}'@(a), a)
	os.rmdir_all(tfolder) or {}
	os.mkdir_all(os.join_path(tfolder, 'sub', 'deeper', a)) or { panic(err.msg()) }
	os.write_file(os.join_path(tfolder, 'a.w', a), '') or { panic(err.msg()) }
	os.write_file(os.join_path(tfolder, '.w', a), '') or { panic(err.msg()) }
	os.write_file(os.join_path(tfolder, 'b.txt', a), '') or { panic(err.msg()) }
	os.write_file(os.join_path(tfolder, 'sub', 'c.w', a), '') or { panic(err.msg()) }
	os.write_file(os.join_path(tfolder, 'sub', 'deeper', 'd.w', a), '') or { panic(err.msg()) }
	os.write_file(os.join_path(tfolder, 'sub', '.hidden.w', a), '') or { panic(err.msg()) }
}

fn testsuite_end() {
	os.rmdir_all(tfolder) or {}
}

struct WalkCount {
	files   int
	w_files int
}

fn count_file(path string, user_data &void) {
	count := &WalkCount(user_data)
	count.files++
	if path.ends_with('.w') {
		count.w_files++
	}
}

fn test_walk() {
	count := WalkCount{}
	os.walk(tfolder, count_file, &count)
	assert count.files == 4
	assert count.w_files == 3
	hidden := WalkCount{}
	os.walk(tfolder, count_file, &hidden, hidden: true)
	assert hidden.files == 6
	assert hidden.w_files == 5
	none_found := WalkCount{}
	os.walk(os.join_path(tfolder, 'missing', context.@allocator), count_file, &none_found)
	assert none_found.files == 0
}

fn test_walk_ext_skips_a_file_named_like_the_extension() {
	files :: os.walk_ext(tfolder, '.w')
	assert files.len == 3
	with_hidden :: os.walk_ext(tfolder, '.w', hidden: true)
	assert with_hidden.len == 4
	for file in with_hidden {
		assert os.file_name(file) != '.w'
	}
}

fn test_chmod() ! {
	$if @os.windows {
		return
	}
	path :: os.join_path(tfolder, 'b.txt', context.@allocator)
	os.chmod(path, u32(0o700))!
	assert os.is_executable(path)
	os.chmod(path, u32(0o600))!
	assert !os.is_executable(path)
	os.chmod(os.join_path(tfolder, 'missing.txt', context.@allocator), u32(0o600)) or { return }
	assert false, 'chmod of a missing file must fail'
}

fn test_readlink() ! {
	$if @os.windows {
		return
	}
	a :: context.@allocator
	link :: os.join_path(tfolder, 'link.w', a)
	os.symlink('sub/c.w', link)!
	assert os.readlink(link, a)! == 'sub/c.w'
	os.readlink(os.join_path(tfolder, 'a.w', a), a) or { return }
	assert false, 'readlink of a regular file must fail'
}
