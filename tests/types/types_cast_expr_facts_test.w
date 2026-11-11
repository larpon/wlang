$test {
	backends: c, jit // TODO: too slow for the VM
}

$load './types_test_helpers.w'

fn test_cast_expr_to_target_type() {
	expect_types('a :: i8(1)', [TypeCheck{ident: 'a', expected_type_ident: 'i8'}])
	expect_types('a :: i16(1)', [TypeCheck{ident: 'a', expected_type_ident: 'i16'}])
	expect_types('a :: i32(1)', [TypeCheck{ident: 'a', expected_type_ident: 'i32'}])
	expect_types('a :: i64(1)', [TypeCheck{ident: 'a', expected_type_ident: 'i64'}])
	expect_types('a :: u8(1)', [TypeCheck{ident: 'a', expected_type_ident: 'u8'}])
	expect_types('a :: u16(1)', [TypeCheck{ident: 'a', expected_type_ident: 'u16'}])
	expect_types('a :: u32(1)', [TypeCheck{ident: 'a', expected_type_ident: 'u32'}])
	expect_types('a :: u64(1)', [TypeCheck{ident: 'a', expected_type_ident: 'u64'}])
	expect_types('a :: f32(1)', [TypeCheck{ident: 'a', expected_type_ident: 'f32'}])
	expect_types('a :: f64(1)', [TypeCheck{ident: 'a', expected_type_ident: 'f64'}])
	expect_types('a :: int(1)', [TypeCheck{ident: 'a', expected_type_ident: 'int'}])
	expect_types('a :: isize(1)', [TypeCheck{ident: 'a', expected_type_ident: 'isize'}])
	expect_types('a :: usize(1)', [TypeCheck{ident: 'a', expected_type_ident: 'usize'}])
}

fn test_cast_expr_with_variable_arg() {
	// `b :: i16(a)` makes `b` `i16`, no matter what declared type of `a` is
	expect_types('a :u8: 12; b :: i16(a)', [
		TypeCheck{ident: 'a', expected_type_ident: 'u8'},
		TypeCheck{ident: 'b', expected_type_ident: 'i16', expected_hints: .const},
	])
	expect_types('a :i32: 5; b :: u32(a)', [
		TypeCheck{ident: 'a', expected_type_ident: 'i32'},
		TypeCheck{ident: 'b', expected_type_ident: 'u32', expected_hints: .const},
	])
	expect_types('a :u32: 7; b :: f64(a)', [
		TypeCheck{ident: 'a', expected_type_ident: 'u32'},
		TypeCheck{ident: 'b', expected_type_ident: 'f64', expected_hints: .const},
	])
}

fn test_cast_to_reference_types() {
	expect_types('a :: &void(0)', [TypeCheck{ident: 'a', expected_type_ident: '&void'}])
	expect_types('a :: &u8(0)', [TypeCheck{ident: 'a', expected_type_ident: '&u8'}])
	expect_types('a :: &i32(0)', [TypeCheck{ident: 'a', expected_type_ident: '&i32'}])
}

fn test_cast_in_infix_expr_to_type() {
	// leftmost cast in arithmetic expressions determine declared type
	expect_types('a :: i32(666) + 1', [TypeCheck{ident: 'a', expected_type_ident: 'i32'}])
	expect_types('a :: i32(666) + 1 - 1 * 1', [TypeCheck{ident: 'a', expected_type_ident: 'i32'}])
	expect_types('a :: u16(10) + 5', [TypeCheck{ident: 'a', expected_type_ident: 'u16'}])
	expect_types('a :: f32(1.5) * 2.0', [TypeCheck{ident: 'a', expected_type_ident: 'f32'}])
}

fn test_non_const_decls() {
	// `:=` and `:T=` declarations should be `compile_time_const` if the value is
	expect_types('a := i16(1)', [TypeCheck{ident: 'a', expected_type_ident: 'i16', expected_hints: .compile_time_const}])
	expect_types('a :u8= 3; b := f32(a)', [
		TypeCheck{ident: 'a', expected_type_ident: 'u8', expected_hints: .compile_time_const},
		TypeCheck{ident: 'b', expected_type_ident: 'f32', expected_hints: .zero},
	])
}
