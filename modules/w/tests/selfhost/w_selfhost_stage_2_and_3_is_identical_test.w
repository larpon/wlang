$test {
	backends: c
}

$import os
$import w.test.build

fn build_wlang(wlang string, out string, src string) {
	a :: context.temp_allocator
	res :: os.execute('${os.quoted_path(wlang, a)} -b c -o ${os.quoted_path(out, a)} ${os.quoted_path(src, a)}'@(a), a)
	assert res.exit_code == 0, res.output
}

fn test_w2_and_w3_are_identical() {
	a :: context.temp_allocator
	w1 := build.w(name: 'w_rebuild_identical_test', allocator: a) or { panic(err.msg()) }
	dir := os.join_path(os.w_tmp_dir(a), 'w_rebuild_identical_test_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	src := os.join_path(os.dir(@w.modules, a), 'cmd', 'wlang.w', a)
	w2 := os.join_path(dir, 'w2', a)
	w3 := os.join_path(dir, 'w3', a)
	build_wlang(w1, w2, src)
	build_wlang(w2, w3, src)
	w2_bytes :: os.read_bytes(w2, a) or { panic(err.msg()) }
	w3_bytes :: os.read_bytes(w3, a) or { panic(err.msg()) }
	assert w2_bytes.len > 0
	is_identical := w2_bytes == w3_bytes
	assert is_identical, '`w2` (${w2_bytes.len} bytes) and `w3` (${w3_bytes.len} bytes) differ'
}
