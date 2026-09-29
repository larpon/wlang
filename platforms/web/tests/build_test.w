// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c
	os: nix
}

$import os
$import w.exe

fn test_build_playground() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or {
		assert false, 'failed to find the W executable: ${err.msg()}'
		return
	}
	emcc :: os.getenv('EMCC', a) or { 'emcc' }
	os.find_abs_path_of_executable(emcc, a) or {
		assert false, '`${emcc}` not found, install Emscripten or set EMCC'
		return
	}
	web_dir :: os.dir(@code.dir, a)
	dist :: os.join_path_single(os.w_tmp_dir(a), 'w_playground_build_${os.getpid()}'@(a), a)
	build_w :: os.join_path_single(web_dir, 'build.w', a)
	res :: os.execute('EMCC="${emcc}" DIST="${dist}" "${w_bin}" -b c run "${build_w}"'@(a), a)
	assert res.exit_code == 0, res.output
	for _, name in [2]string{'assets.js', 'index.html'} {
		assert os.is_file(os.join_path_single(dist, name, a), a), '`${name}` is missing in ${dist}'
	}
	assert os.is_file(os.join_path_single(web_dir, 'build/wlang.wasm', a), a)
	os.rmdir_all(dist, a) or {
		assert false, err.msg()
	}
}
