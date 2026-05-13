import w
import w.asserts
import w.types

const scope_search = w.c_main_fn_scope_id
const scope_defined = w.c_main_fn_scope_id

const test_code_1 = '
\$import sdl

fn main() {
  win := sdl.SDL_CreateWindow(nil, 640, 480, 0)
}
'

fn test_import_module_call_return_type() {
	type_win := types.Pointer{
		type: types.Struct{
			ident: 'SDL_Window'
		}
	}

	code_and_expected := {
		'${test_code_1}': [
			asserts.make_var_type_check(scope_search, 'win', scope_defined, type_win,
				hints: w.Hints.zero()
			),
		]
	}
	asserts.expect_types(code_and_expected)!
}
