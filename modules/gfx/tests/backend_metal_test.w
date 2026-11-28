$test {
	os: macos
}

$import os
$import w.test.build

$load './backend_test_helpers.w'

fn test_metal_offscreen() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_metal_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'metal_offscreen.w', a)
	cmd := '"${w_bin}" -d gfx_backend=metal run "${example}"'@(a)
	res := os.execute(cmd, a)
	if res.exit_code != 0 {
		assert false, 'metal backend unavailable (exit ${res.exit_code}):\n${res.output}'
		return
	}
	if res.output.contains('metal offscreen skipped') {
		assert false, res.output.trim_space(a)
		return
	}
	assert res.output.contains('metal offscreen ok'), 'metal backend did not render:\n${res.output}'
	eprintln('[OK] metal backend rendered offscreen (clear + readback + triangles + texture + MSL shaders)')
}

fn test_metal_gfx_suite() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_metal_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	failures := run_gfx_suite(w_bin, '-d gfx_backend=metal', root, a)
	assert failures.len == 0, '${failures.len} gfx tests failed on the metal backend:\n${failures.join('\n', a)}'
	eprintln('[OK] metal backend passes the gfx tests')
}
