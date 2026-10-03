$import os

fn test_mv_by_cp() {
	a := context.@allocator

	tmp :: os.w_tmp_dir(a)
	// NOTE: PID to make files process-unique to avoid parallel test suite errors...
	pid :: os.getpid()
	root :: os.join_path_single(tmp, 'w_os_mv_by_cp_${pid}'@(a), a)
	os.rmdir_all(root, a) or {}
	os.mkdir(root, allocator: a) or { panic('mkdir failed: ${err.msg()}') }

	// file over existing file
	src :: os.join_path_single(root, 'src.txt', a)
	dst :: os.join_path_single(root, 'dst.txt', a)
	os.write_file(src, 'moved', a) or { panic('write_file failed: ${err.msg()}') }
	os.write_file(dst, 'old', a) or { panic('write_file failed: ${err.msg()}') }
	os.mv_by_cp(src, dst) or { panic('mv_by_cp failed: ${err.msg()}') }
	assert !os.exists(src, a)
	assert (os.read_file(dst, a) or { '' }) == 'moved'

	// `overwrite: false` keep existing target and source
	os.write_file(src, 'again', a) or { panic('write_file failed: ${err.msg()}') }
	refused := ''
	os.mv_by_cp(src, dst, overwrite: false) or { refused = err.msg() }
	assert refused == 'Destination file path already exist'
	assert os.exists(src, a)
	assert (os.read_file(dst, a) or { '' }) == 'moved'

	// missing source
	missing :: os.join_path_single(root, 'missing.txt', a)
	no_src := ''
	os.mv_by_cp(missing, dst) or { no_src = err.msg() }
	assert no_src == "Source path doesn't exist"

	// file into existing directory
	into :: os.join_path_single(root, 'into', a)
	os.mkdir(into, allocator: a) or { panic('mkdir failed: ${err.msg()}') }
	os.mv_by_cp(src, into) or { panic('mv_by_cp into dir failed: ${err.msg()}') }
	assert !os.exists(src, a)
	assert (os.read_file(os.join_path_single(into, 'src.txt', a), a) or { '' }) == 'again'

	// directory tree
	tree :: os.join_path_single(root, 'tree', a)
	sub :: os.join_path_single(tree, 'sub', a)
	os.mkdir_all(sub, allocator: a) or { panic('mkdir_all failed: ${err.msg()}') }
	os.write_file(os.join_path_single(tree, 'a.txt', a), 'a', a) or { panic('write_file failed: ${err.msg()}') }
	os.write_file(os.join_path_single(sub, 'b.txt', a), 'b', a) or { panic('write_file failed: ${err.msg()}') }
	moved :: os.join_path_single(root, 'moved', a)
	os.mv_by_cp(tree, moved) or { panic('mv_by_cp dir failed: ${err.msg()}') }
	assert !os.exists(tree, a)
	assert (os.read_file(os.join_path_single(moved, 'a.txt', a), a) or { '' }) == 'a'
	moved_sub :: os.join_path_single(moved, 'sub', a)
	assert os.is_dir(moved_sub, a)
	assert (os.read_file(os.join_path_single(moved_sub, 'b.txt', a), a) or { '' }) == 'b'

	os.rmdir_all(root, a) or { panic('rmdir_all failed: ${err.msg()}') }
}
