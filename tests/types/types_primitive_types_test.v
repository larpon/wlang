import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_basic_types() {
	code_and_expected := {
		'a :: 1':                [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.int)),
		]
		'a :: 1; b :: 2.0':      [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.int)),
			asserts.make_var_type_check(scope_search, 'b', scope_defined, types.primitive(.f64)),
		]
		'a :: false; b :: true': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.bool)),
			asserts.make_var_type_check(scope_search, 'b', scope_defined, types.primitive(.bool)),
		]
	}
	asserts.expect_types(code_and_expected)!
}
