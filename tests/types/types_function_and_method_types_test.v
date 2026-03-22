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

fn test_fn_type_expr_pointer_return() {
	// fn_type() in parser/types.v must handle .amp so that pointer return types
	// like &void in function type expressions (e.g. callback fn(usize) &void) parse correctly.
	type_fn_ptr_return := types.FnType{
		params: [
			types.Parameter{
				ident: 'callback'
				type:  types.FnType{
					params:      [
						types.Parameter{
							ident: '??TODO??'
							type:  types.primitive(.usize)
						},
					]
					return_type: types.Pointer{
						type: types.c_type_void
					}
				}
			},
		]
	}

	code_and_expected := {
		'fn f1(callback fn(usize) &void) {}': [
			asserts.make_type_check(scope_search, 'f1', scope_defined, type_fn_ptr_return),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_method_types() {
	type_st_with_1_field := types.Struct{
		ident:  'St1f'
		fields: [types.Field{
			ident: 'f1'
			type:  types.primitive(.int)
		}]
	}

	type_fn_1_params_1_return_struct := types.FnType{
		params:      [
			types.Parameter{
				ident: 'a'
				type:  types.primitive(.f64)
			},
		]
		return_type: type_st_with_1_field
	}

	code_and_expected := {
		'struct St1f{ f1 int }; fn f1(a f64) St1f { return St1f{} }; s := f1()': [
			asserts.make_type_check(scope_search, 'f1', scope_defined, type_fn_1_params_1_return_struct),
			asserts.make_var_type_check(scope_search, 's', scope_defined, type_st_with_1_field),
		]
	}
	asserts.expect_types(code_and_expected)!
}
