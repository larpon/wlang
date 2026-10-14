import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_alias_ref_to_primitive_target_types() {
	alias_ref_int := types.Alias{
		ident:       'RefInt'
		target_type: types.Type(types.primitive(.int)).ref()
	}

	alias_ref_u8 := types.Alias{
		ident:       'RefU8'
		target_type: types.Type(types.primitive(.u8)).ref()
	}

	alias_ref_char := types.Alias{
		ident:       'RefChar'
		target_type: types.Type(types.primitive(.char)).ref()
	}

	alias_ref_f64 := types.Alias{
		ident:       'RefF64'
		target_type: types.Type(types.primitive(.f64)).ref()
	}

	alias_ref_void := types.Alias{
		ident:       'RefVoid'
		target_type: types.c_type_void.ref()
	}

	alias_ref_ref_int := types.Alias{
		ident:       'RefRefInt'
		target_type: types.Type(types.primitive(.int)).with_refs(2)
	}

	code_and_expected := {
		'alias RefInt = &int':     [
			asserts.make_type_check(scope_search, 'RefInt', scope_defined, alias_ref_int),
		]
		'alias RefU8 = &u8':       [
			asserts.make_type_check(scope_search, 'RefU8', scope_defined, alias_ref_u8),
		]
		'alias RefChar = &char':   [
			asserts.make_type_check(scope_search, 'RefChar', scope_defined, alias_ref_char),
		]
		'alias RefF64 = &f64':     [
			asserts.make_type_check(scope_search, 'RefF64', scope_defined, alias_ref_f64),
		]
		'alias RefVoid = &void':   [
			asserts.make_type_check(scope_search, 'RefVoid', scope_defined, alias_ref_void),
		]
		'alias RefRefInt = &&int': [
			asserts.make_type_check(scope_search, 'RefRefInt', scope_defined, alias_ref_ref_int),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_alias_ref_to_primitive_var_keeps_alias_identity() {
	alias_ref_u8 := types.Alias{
		ident:       'RefU8'
		target_type: types.Type(types.primitive(.u8)).ref()
	}

	alias_ref_int := types.Alias{
		ident:       'RefInt'
		target_type: types.Type(types.primitive(.int)).ref()
	}

	code_and_expected := {
		'alias RefU8 = &u8; w :RefU8: nil':    [
			asserts.make_type_check(scope_search, 'RefU8', scope_defined, alias_ref_u8),
			asserts.make_var_type_check(scope_search, 'w', scope_defined, alias_ref_u8,
				hints: .const
			),
		]
		'alias RefInt = &int; p :RefInt: nil': [
			asserts.make_type_check(scope_search, 'RefInt', scope_defined, alias_ref_int),
			asserts.make_var_type_check(scope_search, 'p', scope_defined, alias_ref_int,
				hints: .const
			),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_alias_ref_to_primitive_as_fn_param_and_return() {
	alias_ref_int := types.Alias{
		ident:       'RefInt'
		target_type: types.Type(types.primitive(.int)).ref()
	}

	tref_ref_int := types.Type(types.TRef{
		scope_id: 'global.main'
		ident:    'RefInt'
	})

	fn_takes_alias := types.FnType{
		params: [
			types.Parameter{
				ident: 'p'
				type:  tref_ref_int
			},
		]
	}

	fn_takes_and_returns_alias := types.FnType{
		params:      [
			types.Parameter{
				ident: 'p'
				type:  tref_ref_int
			},
		]
		return_type: types.opt_type(tref_ref_int)
	}

	code_and_expected := {
		'alias RefInt = &int; fn takes(p RefInt) {}':               [
			asserts.make_type_check(scope_search, 'RefInt', scope_defined, alias_ref_int),
			asserts.make_type_check(scope_search, 'takes', scope_defined, fn_takes_alias),
		]
		'alias RefInt = &int; fn id(p RefInt) RefInt { return p }': [
			asserts.make_type_check(scope_search, 'RefInt', scope_defined, alias_ref_int),
			asserts.make_type_check(scope_search, 'id', scope_defined, fn_takes_and_returns_alias),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_alias_ref_to_primitive_as_struct_field() {
	alias_ref_int := types.Alias{
		ident:       'RefInt'
		target_type: types.Type(types.primitive(.int)).ref()
	}

	expected_struct := types.Struct{
		ident:    'RefIntField'
		scope_id: scope_defined
		fields:   [
			types.Field{
				ident: 'p'
				type:  types.Type(types.TRef{
					scope_id: 'global.main'
					ident:    'RefInt'
				})
			},
		]
	}

	code_and_expected := {
		'alias RefInt = &int; struct RefIntField { p RefInt }': [
			asserts.make_type_check(scope_search, 'RefInt', scope_defined, alias_ref_int),
			asserts.make_type_check(scope_search, 'RefIntField', scope_defined, expected_struct),
		]
	}
	asserts.expect_types(code_and_expected)!
}
