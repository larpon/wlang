$import os
$import w.test.build

$load './backend_test_helpers.w'

fn test_dx_offscreen() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_dx_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'dx_offscreen.w', a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	// the vkd3d/D3D12 COM headers need a beefy C compiler
	cmd := '"${w_bin}" -b c -cc cc -d gfx_backend=dx run "${example}"'@(a)
	res := os.execute(cmd, a)
	if res.exit_code != 0 {
		assert false, 'directx backend unavailable (exit ${res.exit_code}):\n${res.output}'
		return
	}
	if res.output.contains('no DirectX device') {
		assert false, res.output.trim_space(a)
		return
	}
	assert res.output.contains('dx offscreen ok'), 'directx backend did not render:\n${res.output}'

	eprintln('[OK] directx backend rendered offscreen (clear + readback + triangle + primitives + custom HLSL shader)')
}

fn test_dx_gfx_suite() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_dx_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	lvp := '/usr/share/vulkan/icd.d/lvp_icd.json'
	if os.exists(lvp, a) {
		os.setenv('VK_ICD_FILENAMES', lvp, true)
	}
	failures := run_gfx_suite(w_bin, '-cc cc -d gfx_backend=dx', root, a)
	assert failures.len == 0, '${failures.len} gfx tests failed on the directx backend:\n${failures.join('\n', a)}'
	eprintln('[OK] directx backend passes the gfx tests')
}
