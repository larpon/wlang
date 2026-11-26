$test {
	backends: c
	os: nix
}
$import os
$import w.exe

fn test_android_without_windows() {
	// Test transpiling a `gfx` program for Android with `-d gfx_window=none`.
	a := context.temp_allocator
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_gfx_android_none_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	input := os.join_path_single(dir, 'main.w', a)
	os.write_file(input, '\$import gfx\n\nfn main() {\n\tc := gfx.new(gfx.Desc{}) or { return }\n\tc.free()\n}\n', a) or {
		panic(err.msg())
	}
	output := os.join_path_single(dir, 'main.c', a)
	res := os.execute('"${wlang}" -os android -arch arm64 -d gfx_window=none -o "${output}" "${input}"'@(a), a)
	assert res.exit_code == 0, res.output
	assert os.is_file(output)
}
