$import mem.leak
$import os

fn test_temp_dirs_and_base_free_their_parts() {
	la := leak.make_allocator()
	al := la.allocator()
	for path in ['', '/', 'a/b.w', 'a/b/'] {
		base := os.base(path, al)
		al.free(base.str)
	}
	td := os.temp_dir(al)
	al.free(td.str)
	wtd := os.w_tmp_dir(al)
	al.free(wtd.str)
	assert la.ok(), la.summary(context.temp_allocator)
}

fn test_mkdir_all_and_walk_ext_free_their_parts() ! {
	root := os.join_path_single(os.w_tmp_dir(), 'w_os_path_no_leak_test_${os.getpid()}')
	la := leak.make_allocator()
	al := la.allocator()
	os.mkdir_all(os.join_path_single(root, 'a/b/c'), allocator: al)!
	os.write_file(os.join_path_single(root, 'a/x.w'), 'fn main() {}')!
	os.write_file(os.join_path_single(root, 'a/b/y.txt'), '')!
	found := os.walk_ext(root, '.w', allocator: al)
	assert found.len == 1
	for f in found {
		al.free(f.str)
	}
	found.free()
	os.rmdir_all(root)!
	assert la.ok(), la.summary(context.temp_allocator)
}
