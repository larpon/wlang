$import os

fn copy_into(dir string) ! {
	file_name := os.join_path_single(os.w_tmp_dir(), 'w_local_shadows_module_fn_${os.getpid()}.txt')
	os.write_file(file_name, 'x')!
	os.cp(file_name, dir)!
	os.rm(file_name)!
}

fn test_local_shadows_module_fn() {
	dir := os.join_path_single(os.w_tmp_dir(), 'w_local_shadows_module_fn_${os.getpid()}')
	os.mkdir_all(dir) or { panic(err.msg()) }
	copy_into(dir) or { panic(err.msg()) }
	os.rmdir_all(dir) or { panic(err.msg()) }
}
