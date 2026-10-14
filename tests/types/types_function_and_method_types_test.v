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
			asserts.make_var_type_check(scope_search, 's', scope_defined, type_fn,
				hints: w.Hints.zero()
			),
		]
		'fn f1(a f64) {}; s := f1': [
			asserts.make_type_check(scope_search, 'f1', scope_defined, type_fn_1_params),
			asserts.make_var_type_check(scope_search, 's', scope_defined, type_fn_1_params,
				hints: w.Hints.zero()
			),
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
							ident: ''
							type:  types.primitive(.usize)
						},
					]
					return_type: types.opt_type(types.c_type_void.ref())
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

fn test_fn_type_alias() {
	alias_target := types.FnType{
		params:      [
			types.Parameter{
				ident: ''
				type:  types.Type(types.primitive(.int)).ref()
			},
		]
		return_type: types.opt_type(types.primitive(.f32))
	}

	expected_alias := types.Alias{
		ident:       'FnCbType'
		target_type: alias_target
	}

	expected_struct := types.Struct{
		ident:    'St'
		scope_id: scope_defined
		fields:   [
			types.Field{
				ident: 'cb'
				type:  types.Type(types.TRef{
					scope_id: 'global.main'
					ident:    'FnCbType'
				})
			},
		]
	}

	code_and_expected := {
		'alias FnCbType = fn(&int) f32':                            [
			asserts.make_type_check(scope_search, 'FnCbType', scope_defined, expected_alias),
		]
		'alias FnCbType = fn(&int) f32; cb :FnCbType: nil':         [
			asserts.make_type_check(scope_search, 'FnCbType', scope_defined, expected_alias),
			asserts.make_var_type_check(scope_search, 'cb', scope_defined, expected_alias,
				hints: .const
			),
		]
		'alias FnCbType = fn(&int) f32; struct St { cb FnCbType }': [
			asserts.make_type_check(scope_search, 'FnCbType', scope_defined, expected_alias),
			asserts.make_type_check(scope_search, 'St', scope_defined, expected_struct),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_fn_type_alias_signatures() {
	mk_param := fn (type types.Type) types.Parameter {
		return types.Parameter{
			ident: ''
			type:  type
		}
	}

	alias_fn_int_r_int := types.Alias{
		ident:       'FnIntRInt'
		target_type: types.FnType{
			params:      [mk_param(types.primitive(.int))]
			return_type: types.opt_type(types.primitive(.int))
		}
	}

	alias_fn_int_int_r_int := types.Alias{
		ident:       'FnIntIntRInt'
		target_type: types.FnType{
			params:      [mk_param(types.primitive(.int)), mk_param(types.primitive(.int))]
			return_type: types.opt_type(types.primitive(.int))
		}
	}

	alias_fn_int_f64_r_bool := types.Alias{
		ident:       'FnIntF64RBool'
		target_type: types.FnType{
			params:      [mk_param(types.primitive(.int)), mk_param(types.primitive(.f64))]
			return_type: types.opt_type(types.primitive(.bool))
		}
	}

	alias_fn_r_int := types.Alias{
		ident:       'FnRInt'
		target_type: types.FnType{
			params:      []
			return_type: types.opt_type(types.primitive(.int))
		}
	}

	alias_fn_void := types.Alias{
		ident:       'FnVoid'
		target_type: types.FnType{
			params:      []
			return_type: types.opt_type(types.c_type_void)
		}
	}

	alias_fn_str_r_str := types.Alias{
		ident:       'FnStrRStr'
		target_type: types.FnType{
			params:      [mk_param(types.c_type_string)]
			return_type: types.opt_type(types.c_type_string)
		}
	}

	alias_fn_bool_rune_void := types.Alias{
		ident:       'FnBoolRuneVoid'
		target_type: types.FnType{
			params:      [mk_param(types.primitive(.bool)), mk_param(types.c_type_rune)]
			return_type: types.opt_type(types.c_type_void)
		}
	}

	alias_fn_ptrint_r_f32 := types.Alias{
		ident:       'FnPtrIntRF32'
		target_type: types.FnType{
			params:      [mk_param(types.Type(types.primitive(.int)).ref())]
			return_type: types.opt_type(types.primitive(.f32))
		}
	}

	alias_fn_ptrint_ptrf64_r_ptrvoid := types.Alias{
		ident:       'FnPtrIntPtrF64RPtrVoid'
		target_type: types.FnType{
			params:      [
				mk_param(types.Type(types.primitive(.int)).ref()),
				mk_param(types.Type(types.primitive(.f64)).ref()),
			]
			return_type: types.opt_type(types.c_type_void.ref())
		}
	}

	alias_fn_int_r_ptrint := types.Alias{
		ident:       'FnIntRPtrInt'
		target_type: types.FnType{
			params:      [mk_param(types.primitive(.int))]
			return_type: types.opt_type(types.Type(types.primitive(.int)).ref())
		}
	}

	code_and_expected := {
		'alias FnIntRInt = fn(int) int':                       [
			asserts.make_type_check(scope_search, 'FnIntRInt', scope_defined, alias_fn_int_r_int),
		]
		'alias FnIntIntRInt = fn(int, int) int':               [
			asserts.make_type_check(scope_search, 'FnIntIntRInt', scope_defined, alias_fn_int_int_r_int),
		]
		'alias FnIntF64RBool = fn(int, f64) bool':             [
			asserts.make_type_check(scope_search, 'FnIntF64RBool', scope_defined, alias_fn_int_f64_r_bool),
		]
		'alias FnRInt = fn() int':                             [
			asserts.make_type_check(scope_search, 'FnRInt', scope_defined, alias_fn_r_int),
		]
		'alias FnVoid = fn()':                                 [
			asserts.make_type_check(scope_search, 'FnVoid', scope_defined, alias_fn_void),
		]
		'alias FnStrRStr = fn(string) string':                 [
			asserts.make_type_check(scope_search, 'FnStrRStr', scope_defined, alias_fn_str_r_str),
		]
		'alias FnBoolRuneVoid = fn(bool, rune)':               [
			asserts.make_type_check(scope_search, 'FnBoolRuneVoid', scope_defined, alias_fn_bool_rune_void),
		]
		'alias FnPtrIntRF32 = fn(&int) f32':                   [
			asserts.make_type_check(scope_search, 'FnPtrIntRF32', scope_defined, alias_fn_ptrint_r_f32),
		]
		'alias FnPtrIntPtrF64RPtrVoid = fn(&int, &f64) &void': [
			asserts.make_type_check(scope_search, 'FnPtrIntPtrF64RPtrVoid', scope_defined,
				alias_fn_ptrint_ptrf64_r_ptrvoid),
		]
		'alias FnIntRPtrInt = fn(int) &int':                   [
			asserts.make_type_check(scope_search, 'FnIntRPtrInt', scope_defined, alias_fn_int_r_ptrint),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_method_types() {
	type_st_with_1_field := types.Struct{
		ident:    'St1f'
		scope_id: scope_defined
		fields:   [types.Field{
			ident: 'f1'
			type:  types.primitive(.int)
		}]
	}

	tref_st1f := types.Type(types.TRef{
		scope_id: 'global.main'
		ident:    'St1f'
	})

	type_fn_1_params_1_return_struct := types.FnType{
		params:      [
			types.Parameter{
				ident: 'a'
				type:  types.primitive(.f64)
			},
		]
		return_type: types.opt_type(tref_st1f)
	}

	code_and_expected := {
		'struct St1f{ f1 int }; fn f1(a f64) St1f { return St1f{} }; s := f1(1.0)': [
			asserts.make_type_check(scope_search, 'f1', scope_defined, type_fn_1_params_1_return_struct),
			asserts.make_var_type_check(scope_search, 's', scope_defined, type_st_with_1_field,
				hints: w.Hints.zero()
			),
		]
	}
	asserts.expect_types(code_and_expected)!
}
