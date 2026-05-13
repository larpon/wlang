import w.asserts
import w
import w.types

const scope_search = w.c_global_ident + '.' + w.c_main_fn_ident
const scope_defined = w.c_global_ident + '.' + w.c_main_fn_ident

fn test_cast_expr_to_target_type() {
	code_and_expected := {
		'a :: i8(1)':    [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i8)),
		]
		'a :: i16(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i16)),
		]
		'a :: i32(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i32)),
		]
		'a :: i64(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i64)),
		]
		'a :: u8(1)':    [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u8)),
		]
		'a :: u16(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u16)),
		]
		'a :: u32(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u32)),
		]
		'a :: u64(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u64)),
		]
		'a :: f32(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.f32)),
		]
		'a :: f64(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.f64)),
		]
		'a :: int(1)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.int)),
		]
		'a :: isize(1)': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.isize)),
		]
		'a :: usize(1)': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.usize)),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_cast_expr_with_variable_arg() {
	// `b :: u32(a)` should bind `b` to u32, regardless of `a`'s declared type
	code_and_expected := {
		'a :u8: 12; b :: i16(a)': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u8)),
			asserts.make_var_type_check(scope_search, 'b', scope_defined, types.primitive(.i16),
				hints: .const
			),
		]
		'a :i32: 5; b :: u32(a)': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i32)),
			asserts.make_var_type_check(scope_search, 'b', scope_defined, types.primitive(.u32),
				hints: .const
			),
		]
		'a :u32: 7; b :: f64(a)': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u32)),
			asserts.make_var_type_check(scope_search, 'b', scope_defined, types.primitive(.f64),
				hints: .const
			),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_cast_to_reference_types() {
	// `&Type(<expr>)` casts produce a `Pointer<...>` type for the variable
	code_and_expected := {
		'a :: &void(0)': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.Pointer{
				type: types.c_type_void
			}),
		]
		'a :: &u8(0)':   [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.Pointer{
				type: types.primitive(.u8)
			}),
		]
		'a :: &i32(0)':  [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.Pointer{
				type: types.primitive(.i32)
			}),
		]
	}
	asserts.expect_types(code_and_expected)!
}

fn test_cast_in_infix_expr_to_type() {
	// The leftmost cast in an arithmetic expression should determine the declared type
	code_and_expected := {
		'a :: i32(666) + 1':         [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i32)),
		]
		'a :: i32(666) + 1 - 1 * 1': [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.i32)),
		]
		'a :: u16(10) + 5':          [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.u16)),
		]
		'a :: f32(1.5) * 2.0':       [
			asserts.make_var_type_check(scope_search, 'a', scope_defined, types.primitive(.f32)),
		]
	}
	asserts.expect_types(code_and_expected)!
}
