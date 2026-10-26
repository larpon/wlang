$import sdl

fn test_import_module_call_return_type() {
	assert $typeof(sdl.create_window(nil, 640, 480, 0)).name == '&Window' // TODO: expose `sdl` module part...
	assert $typeof(sdl.create_window(nil, 640, 480, 0)).kind == .pointer
}
