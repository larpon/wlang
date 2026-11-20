$import os
$import w.test.build

$load './backend_test_helpers.w'

fn test_gl_offscreen() {
	a := context.temp_allocator
	w_bin :: build.w(name: 'w_for_gl_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'gl_offscreen.w', a)
	os.setenv('EGL_PLATFORM', 'surfaceless', true)
	os.setenv('LIBGL_ALWAYS_SOFTWARE', '1', true)
	cmd := '"${w_bin}" -b c -d gfx_backend=gl run "${example}"'@(a)
	res := os.execute(cmd, a)
	if res.exit_code != 0 {
		assert false, 'gl backend unavailable (exit ${res.exit_code}):\n${res.output}'
		return
	}
	if res.output.contains('gl offscreen skipped') {
		assert false, res.output.trim_space(a)
		return
	}
	assert res.output.contains('gl offscreen ok'), 'gl backend did not render:\n${res.output}'
	eprintln('[OK] gl backend rendered offscreen via EGL')
}

fn test_gl_gfx_suite() {
	a := context.temp_allocator
	w_bin := build.w(name: 'w_for_gl_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	os.setenv('EGL_PLATFORM', 'surfaceless', true)
	os.setenv('LIBGL_ALWAYS_SOFTWARE', '1', true)
	failures := run_gfx_suite(w_bin, '-d gfx_backend=gl', root, a)
	assert failures.len == 0, '${failures.len} gfx tests failed on the gl backend:\n${failures.join('\n', a)}'
	eprintln('[OK] gl backend passes the gfx tests')
}
