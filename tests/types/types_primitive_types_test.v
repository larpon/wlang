import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_basic_inferred_types() {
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

fn test_basic_types() {
	code_and_expected := {
		'a :i8: 1':      [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i8)),
		]
		'a :u8: 1':      [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u8)),
		]
		'a :i16: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i16)),
		]
		'a :u16: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u16)),
		]
		'a :i32: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i32)),
		]
		'a :u32: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u32)),
		]
		'a :i64: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i64)),
		]
		'a :u64: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u64)),
		]
		'a :f32: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.f32)),
		]
		'a :f64: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.f64)),
		]
		'a :int: 1':     [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.int)),
		]
		'a :isize: 1':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.isize)),
		]
		'a :usize: 1':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.usize)),
		]
		'a :bool: true': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.bool)),
		]
		'a :char: 0':    [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.char)),
		]
		// TODO: support for "`"
		// 'a :rune: `a`':  [
		// 	asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.rune)),
		// ]
		// 'a :rune: `🌎`':  [
		// 	asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.rune)),
		// ]
	}
	asserts.expect_types(code_and_expected)!
}
