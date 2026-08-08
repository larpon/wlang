$import mem
$import os

fn run(a mem.Allocator) ! {
	tmp :: os.w_tmp_dir(a)
	// NOTE: use PID to make files unique per process to avoid parallel test suite errors...
	root :: os.join_path_single(tmp, 'w_os_ls_${os.getpid()}'@(a), a)
	deep :: os.join_path_single(root, 'sub/deeper', a)
	os.mkdir_all(deep, allocator: a)!

	os.write_file(os.join_path_single(root, 'one.txt', a), 'one', a)!
	os.write_file(os.join_path_single(root, '.hidden', a), 'dot', a)!
	os.write_file(os.join_path_single(deep, 'two.bin', a), 'two', a)!

	// `.` and `..` should be omitted but .dot files should not
	names :: os.ls(root, a)!
	assert names.len == 3
	seen := 0
	for n in names {
		assert n != '.'
		assert n != '..'
		if n == 'one.txt' || n == '.hidden' || n == 'sub' {
			seen = seen + 1
		}
		a.free(n.str)
	}
	assert seen == 3
	names.free()

	inner :: os.ls(deep, a)!
	assert inner.len == 1
	assert inner[0] == 'two.bin'
	a.free(inner[0].str)
	inner.free()

	missing :: os.ls(os.join_path_single(root, 'nope', a), a) or {
		assert err.msg().len > 0
		[]string{@allocator: a}
	}
	assert missing.len == 0
	missing.free()

	os.rmdir_all(root, a)!
	assert !os.exists(root, a)
	assert !os.is_dir(deep, a)
}

fn main() {
	run(context.@allocator) or { panic(err.msg()) }
	println('ok')
}
