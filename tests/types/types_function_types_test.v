import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_function_types() {
	type_fn := types.FnType{}

	type_fn_1_params := types.FnType{
		params: [
			types.Parameter{
				ident: 'a'
				type:  types.primitive(.f64)
			},
		]
	}
	code_and_expected := {
		'fn f1() {}; s := f1':      [
			asserts.make_type_check(scope_search, 'f1', scope_defined, type_fn),
			asserts.make_var_type_check(scope_search, 's', scope_defined, type_fn),
		]
		'fn f1(a f64) {}; s := f1': [
			asserts.make_type_check(scope_search, 'f1', scope_defined, type_fn_1_params),
			asserts.make_var_type_check(scope_search, 's', scope_defined, type_fn_1_params),
		]
	}
	asserts.expect_types(code_and_expected)!
}
