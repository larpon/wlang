$test {
	backends: c, jit // TODO: too slow for the VM
}

$load './types_test_helpers.w'

c_test_code_1 :: '
\$import sdl

fn main() {
  win := sdl.create_window(nil, 640, 480, 0)
}
'

fn test_import_module_call_return_type() {
	expect_types(c_test_code_1, [
		TypeCheck{scope_id: w.c_main_fn_scope_id, ident: 'win', expected_decl_scope_id: w.c_main_fn_scope_id, expected_type_ident: '&Window', expected_hints: .zero, expected_type_desc: '&alias Window = tref(global.sdl.SDL_Window)'},
	])
}
