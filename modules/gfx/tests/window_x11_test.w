$test {
	// TODO: running on both backends fail??
	// FAIL modules/gfx/tests/window_x11_test.w
	//   output line 1 differs:
	//     vm: The XKEYBOARD keymap compiler (xkbcomp) reports:
	//      c: (EE)
	backends: c
}

$import os
$import time
$import w.build

fn test_x11_window() {
	a := context.temp_allocator
	xwl := os.find_abs_path_of_executable('Xwayland', a) or {
		assert false, 'Xwayland not found'
		return
	}
	disp := ':97'
	process := os.new_process(xwl, a)
	process.set_args([]string{len: 1, init: disp, @allocator: a})
	process.run()
	defer {
		process.signal_kill()
		process.wait()
		process.free()
	}
	ready := false
	for _ in 0..30 {
		if os.exists('/tmp/.X11-unix/X97', a) {
			ready = true
			break
		}
		time.sleep(100 * time.millisecond)
	}
	if !ready {
		assert false, 'XWayland did not start (no wayland session?)'
		return
	}
	w_bin :: build.w(name: 'w_for_x11_test', allocator: a) or { panic(err.msg()) }
	root := os.real_path(os.dir(@w.modules, a), a)
	example :: os.join_path(root, 'examples', 'gfx', 'x11_window.w', a)
	os.setenv('DISPLAY', disp, true)
	cmd := '"${w_bin}" -d gfx_window=x11 -d auto_quit=2 run "${example}"'@(a)
	res := os.execute(cmd, a)
	if res.output.contains('no X server') {
		assert false, res.output.trim_space(a)
		return
	}
	assert res.exit_code == 0, 'x11 window run failed:\n${res.output}'
	assert res.output.contains('x11 ok'), 'x11 window did not complete:\n${res.output}'
	eprintln('[OK] x11 window rendered via XWayland')

	// placement: XWayland runs without a window manager, so the server honors the
	// requested position exactly and both it and the move must read back
	place :: os.join_path(root, 'modules', 'gfx', 'tests', 'testdata', 'window_place.w', a)
	pres := os.execute('"${w_bin}" -d gfx_window=x11 run "${place}"'@(a), a)
	if pres.output.contains('no X server') {
		assert false, pres.output.trim_space(a)
		return
	}
	assert pres.exit_code == 0, 'x11 window placement failed:\n${pres.output}'
	assert pres.output.contains('x11 window place ok'), 'x11 window placement failed:\n${pres.output}'
	eprintln('[OK] x11 window placed and moved')
}
