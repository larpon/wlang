// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import os
$import w.test.build

c_threaded_program :: "\$import audio\nrm := audio.new_resource_manager() or { panic(err.msg()) }\nprintln('is_threaded=\${rm.is_threaded()}')\nrm.free()\n"

fn test_browser_resource_manager_runs_jobs_without_threads() {
	a := context.temp_allocator
	emcc :: os.find_abs_path_of_executable('emcc', a) or {
		assert false, '`emcc` of Emscripten is not in PATH'
		return
	}
	node :: os.find_abs_path_of_executable('node', a) or {
		assert false, '`node` is not in PATH'
		return
	}
	w_bin :: build.w(name: 'w_audio_emscripten_test', allocator: a) or { panic(err.msg()) }
	dir :: os.join_path(os.w_tmp_dir(a), 'w_audio_emscripten_${os.getpid()}'@(a), a)
	os.mkdir_all(dir) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	src :: os.join_path(dir, 'threaded.w', a)
	os.write_file(src, c_threaded_program, a) or { panic(err.msg()) }
	js :: os.join_path(dir, 'threaded.js', a)
	build_res := os.execute('"${w_bin}" -os wasm32_emcc -cc "${emcc}" -o "${js}" "${src}"'@(a), a)
	assert build_res.exit_code == 0, 'browser build failed:\n${build_res.output}'

	res := os.execute('"${node}" "${js}"'@(a), a)
	assert res.exit_code == 0, 'node run failed:\n${res.output}'
	assert res.output.contains('is_threaded=false'), 'unexpected output:\n${res.output}'
}
