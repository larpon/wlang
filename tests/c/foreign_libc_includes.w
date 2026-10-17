$import mem
$import os

fn run(a mem.Allocator) ! {
	tmp :: os.w_tmp_dir(a)
	// NOTE: use PID to make files unique per process to avoid parallel test suite errors...
	root :: os.join_path_single(tmp, 'w_c_foreign_${os.getpid()}'@(a), a)
	os.mkdir_all(root, allocator: a)!

	file :: os.join_path_single(root, 'one.txt', a)
	os.write_file(file, 'one', a)!

	// `opendir`/`readdir`/`closedir` (dirent.h)
	names :: os.ls(root, a)!
	assert names.len == 1
	assert names[0] == 'one.txt'

	// `fopen` (stdio.h)
	content :: os.read_file(file, a)!
	assert content == 'one'

	// `realpath` (stdlib.h)
	assert os.real_path(root, a).len > 0

	// `getenv` (stdlib.h)
	path_env :: os.getenv('PATH', a) or { ''.clone(a) }
	assert path_env.len >= 0

	// `popen` (stdio.h)
	res :: os.execute('echo hi', a)
	assert res.exit_code == 0

	assert root !in ['/', './', '..']
	os.rmdir_all(root, a)!
	assert !os.exists(root, a)
}

fn main() {
	run(context.@allocator) or { panic(err.msg()) }
}
