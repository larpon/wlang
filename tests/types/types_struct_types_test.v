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
	type_st_with_2_methods := types.Struct{
		ident:   'St2m'
		methods: [
			types.Method{
				ident: 'm1'
				type:  types.FnType{
					params: [
						types.Parameter{
							ident: 's'
							type:  types.Struct{
								ident: 'St2m'
							}
						},
					]
				}
			},
			types.Method{
				ident: 'm2'
				type:  types.FnType{
					params: [
						types.Parameter{
							ident: 's'
							type:  types.Type(types.Struct{
								ident:   'St2m'
								fields:  []
								methods: [
									types.Method{
										ident: 'm1'
										type:  types.FnType{
											params: [
												types.Parameter{
													ident: 's'
													type:  types.Type(types.Struct{
														ident:   'St2m'
														fields:  []
														methods: []
													})
												},
											]
										}
									},
								]
							})
						},
					]
				}
			},
		]
	}
	type_st_with_1_field_1_method := types.Struct{
		ident:   'St1f1m'
		fields:  [types.Field{
			ident: 'f1'
			type:  types.primitive(.f64)
		}]
		methods: [
			types.Method{
				ident: 'm1'
				type:  types.FnType{
					params: [
						types.Parameter{
							ident: 's'
							type:  types.Struct{
								ident:  'St1f1m'
								fields: [
									types.Field{
										ident: 'f1'
										type:  types.primitive(.f64)
									},
								]
							}
						},
					]
				}
			},
		]
	}

	code_and_expected := {
		'struct St {}; a :: St{}':                                                                                   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st),
			asserts.make_type_check(scope_search, 'St', scope_defined, type_st),
		]
		'struct St1f { f1 int }; a :: St1f{}':                                                                       [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_field),
			asserts.make_type_check(scope_search, 'St1f', scope_defined, type_st_with_1_field),
		]
		'struct St2f { f1 int; f2 f64 }; a :: St2f{}':                                                               [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_2_fields),
			asserts.make_type_check(scope_search, 'St2f', scope_defined, type_st_with_2_fields),
		]
		// We make a call to m1() so it does not get removed as "unused"
		'struct St1m {}; fn (s St1m) m1() {}; a :: St1m{}; a.m1()':                                                  [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_method),
			asserts.make_type_check(scope_search, 'St1m', scope_defined, type_st_with_1_method),
		]
		'struct St1m1r {}; fn (s St1m1r) m1r() int { return 0 }; a :: St1m1r{}; a.m1r()':                            [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_method_with_return),
			asserts.make_type_check(scope_search, 'St1m1r', scope_defined, type_st_with_1_method_with_return),
		]
		'struct St2m {}; fn (s St2m) m1() { return 0 }; fn (s St2m) m2() { return 0 }; a :: St2m{}; a.m1(); a.m2()': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_2_methods),
			asserts.make_type_check(scope_search, 'St2m', scope_defined, type_st_with_2_methods),
		]
		'struct St1f1m { f1 f64 }; fn (s St1f1m) m1() {}; a :: St1f1m{}; a.m1()':                                    [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, type_st_with_1_field_1_method),
			asserts.make_type_check(scope_search, 'St1f1m', scope_defined, type_st_with_1_field_1_method),
		]
	}
	asserts.expect_types(code_and_expected)!
}
