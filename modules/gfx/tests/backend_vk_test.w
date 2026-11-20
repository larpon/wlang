$import os
$import w.test.build

$load './backend_test_helpers.w'

fn test_vk_offscreen() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_vk_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'vk_offscreen.w', a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	cmd := '"${w_bin}" -b c -d gfx_backend=vulkan run "${example}"'@(a)
	res := os.execute(cmd, a)
	if res.exit_code != 0 {
		assert false, 'vulkan backend unavailable (exit ${res.exit_code}):\n${res.output}'
		return
	}
	if res.output.contains('no Vulkan device') {
		assert false, res.output.trim_space(a)
		return
	}
	assert res.output.contains('vk offscreen ok'), 'vulkan backend did not render:\n${res.output}'
	eprintln('[OK] vulkan backend rendered offscreen (clear + readback + triangle + primitives + custom SPIR-V shader)')
}

fn test_vk_gfx_suite() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_vk_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	failures := run_gfx_suite(w_bin, '-d gfx_backend=vulkan', root, a)
	assert failures.len == 0, '${failures.len} gfx tests failed on the vulkan backend:\n${failures.join('\n', a)}'
	eprintln('[OK] vulkan backend passes the gfx tests')
}

fn test_vk_offscreen_gcc() {
	a := context.temp_allocator
	os.find_abs_path_of_executable('gcc', a) or {
		assert false, 'gcc not found'
		return
	}
	w_bin :: build.w(name: 'w_for_vk_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'vk_offscreen.w', a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	res := os.execute('"${w_bin}" -b c -cc gcc -d gfx_backend=vulkan run "${example}"'@(a), a)
	assert res.exit_code == 0, 'vulkan backend failed with gcc (exit ${res.exit_code}):\n${res.output}'
	assert res.output.contains('vk offscreen ok'), 'vulkan backend did not render with gcc:\n${res.output}'
}
