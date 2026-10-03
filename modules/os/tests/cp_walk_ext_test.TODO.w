$import os

fn test_root() string {
	return os.join_path_single(os.temp_dir(), 'w_os_cp_walk_ext_test_${os.getpid()}')
}

fn test_cp(root string) ! {
	old_file_name := os.join_path_single(root, 'cp_example.txt')
	new_file_name := os.join_path_single(root, 'cp_new_example.txt')
	os.write_file(old_file_name, 'Test data 1 2 3, W is awesome #$%^[]!~⭐')!
	os.cp(old_file_name, new_file_name)!
	old_file := os.read_file(old_file_name)!
	new_file := os.read_file(new_file_name)!
	assert old_file == new_file
	// the destination exists
	failed := false
	os.cp(old_file_name, new_file_name, fail_if_exists: true) or { failed = true }
	assert failed
	os.rm(old_file_name)!
	os.rm(new_file_name)!
}

fn test_cp_to_folder(root string) ! {
	file_name := os.join_path_single(root, 'cp_to_folder_example.txt')
	folder := os.join_path_single(root, 'test_cp_to_folder')
	os.mkdir(folder)!
	os.write_file(file_name, 'Test data 1 2 3, W is awesome #$%^[]!~⭐')!
	os.cp(file_name, folder)!
	new_file_path := os.join_path_single(folder, 'cp_to_folder_example.txt')
	old_file := os.read_file(file_name)!
	new_file := os.read_file(new_file_path)!
	assert old_file == new_file
	os.rm(file_name)!
	os.rm(new_file_path)!
	os.rmdir(folder)!
}

fn test_walk_ext(root string) ! {
	base := os.join_path_single(root, 'myfolder')
	for dir in ['a1/a2/a3', 'f1/f2/f3', '.hidden'] {
		os.mkdir_all(os.join_path_single(base, dir))!
	}
	for file in [
		'a1/1.txt',
		'a1/a2/a3/x.txt',
		'f1/0.txt',
		'f1/f2/f3/a.txt',
		'f1/f2/f3/d.md',
		'another.md',
		'.hidden/h.txt',
	] {
		os.write_file(os.join_path_single(base, file), file)!
	}
	top := os.walk_ext(base, '.txt')
	assert top.len == 4
	for p in top {
		assert p.starts_with(base)
		assert p.ends_with('.txt')
		assert !p.contains('.hidden')
	}
	with_hidden := os.walk_ext(base, '.txt', hidden: true)
	assert with_hidden.len == 5
	sub := os.walk_ext(os.join_path_single(base, 'a1/a2'), '.txt')
	assert sub.len == 1
	assert sub[0].ends_with('x.txt')
	mds := os.walk_ext(base, '.md')
	assert mds.len == 2
	none_found := os.walk_ext(os.join_path_single(root, 'does_not_exist'), '.txt')
	assert none_found.len == 0
}

fn test_quoted_path() {
	$if @os.windows {
		assert os.quoted_path('a b') == '"a b"'
	} $else {
		assert os.quoted_path('a b') == "'a b'"
	}
}

fn main() {
	root := test_root()
	os.mkdir_all(root) or { panic(err.msg()) }
	test_cp(root) or { panic(err.msg()) }
	test_cp_to_folder(root) or { panic(err.msg()) }
	test_walk_ext(root) or { panic(err.msg()) }
	os.rmdir_all(root) or { panic(err.msg()) }
	test_quoted_path()
}
