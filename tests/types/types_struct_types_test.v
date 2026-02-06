import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_struct_types() {
	type_st := types.Struct{
		ident: 'St'
	}
	type_st_with_1_field := types.Struct{
		ident:  'St1f'
		fields: [types.Field{
			ident: 'f1'
			type:  types.primitive(.int)
		}]
	}
	type_st_with_2_fields := types.Struct{
		ident:  'St2f'
		fields: [types.Field{
			ident: 'f1'
			type:  types.primitive(.int)
		}, types.Field{
			ident: 'f2'
			type:  types.primitive(.f64)
		}]
	}
	type_st_with_1_method := types.Struct{
		ident:   'St1m'
		methods: [
			types.Method{
				ident: 'm1'
				type:  types.FnType{
					params: [
						types.Parameter{
							ident: 's'
							type:  types.Struct{
								ident: 'St1m'
							}
						},
					]
				}
			},
		]
	}
	type_st_with_1_method_with_return := types.Struct{
		ident:   'St1m1r'
		methods: [
			types.Method{
				ident: 'm1r'
				type:  types.FnType{
					params:      [
						types.Parameter{
							ident: 's'
							type:  types.Struct{
								ident: 'St1m1r'
							}
						},
					]
					return_type: types.primitive(.int)
				}
			},
		]
	}

	// pub struct FnType {
	// pub:
	// 	params []Parameter
	// 	return_type ?Type
	// }

	code_and_expected := {
		'struct St {}; a :: St{}':                                                        [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st),
			asserts.make_type_check(scope_search, 'St', scope_defined, type_st),
		]
		'struct St1f { f1 int }; a :: St1f{}':                                            [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_field),
			asserts.make_type_check(scope_search, 'St1f', scope_defined, type_st_with_1_field),
		]
		'struct St2f { f1 int; f2 f64 }; a :: St2f{}':                                    [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_2_fields),
			asserts.make_type_check(scope_search, 'St2f', scope_defined, type_st_with_2_fields),
		]
		'struct St1m {}; fn (s St1m) m1() {}; a :: St1m{}; a.m1()':                       [// We make a call to m1() so it does not get removed as "unused"
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_method),
			asserts.make_type_check(scope_search, 'St1m', scope_defined, type_st_with_1_method),
		]
		'struct St1m1r {}; fn (s St1m1r) m1r() int { return 0 }; a :: St1m1r{}; a.m1r()': [// We make a call to m1() so it does not get removed as "unused"
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_method_with_return),
			asserts.make_type_check(scope_search, 'St1m1r', scope_defined, type_st_with_1_method_with_return),
		]
	}
	asserts.expect_types(code_and_expected)!
}
