$import os
$import w.test.build

$load './backend_test_helpers.w'

fn test_webgpu_offscreen() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_webgpu_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'webgpu_offscreen.w', a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	cmd := '"${w_bin}" -b c -d gfx_backend=webgpu run "${example}"'@(a)
	res := os.execute(cmd, a)
	if res.exit_code != 0 {
		assert false, 'webgpu backend unavailable (exit ${res.exit_code}):\n${res.output}'
		return
	}
	if res.output.contains('no WebGPU device') {
		assert false, res.output.trim_space(a)
		return
	}
	assert res.output.contains('webgpu offscreen ok'), 'webgpu backend did not render:\n${res.output}'
	eprintln('[OK] webgpu backend rendered offscreen (clear + texture readback + triangle + primitives)')
}

fn test_webgpu_gfx_suite() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_webgpu_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	failures := run_gfx_suite(w_bin, '-d gfx_backend=webgpu', root, a)
	assert failures.len == 0, '${failures.len} gfx tests failed on the webgpu backend:\n${failures.join('\n', a)}'
	eprintln('[OK] webgpu backend passes the gfx tests')
}

fn test_webgpu_offscreen_gcc() {
	a := context.temp_allocator
	os.find_abs_path_of_executable('gcc', a) or {
		assert false, 'gcc not found'
		return
	}
	w_bin :: build.w(name: 'w_for_webgpu_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'webgpu_offscreen.w', a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	res := os.execute('"${w_bin}" -b c -cc gcc -d gfx_backend=webgpu run "${example}"'@(a), a)
	assert res.exit_code == 0, 'webgpu backend failed with gcc (exit ${res.exit_code}):\n${res.output}'
	assert res.output.contains('webgpu offscreen ok'), 'webgpu backend did not render with gcc:\n${res.output}'
}
