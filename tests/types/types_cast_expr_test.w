fn test_cast_expr_to_target_type() {
	a_i8 :: i8(1)
	assert $typeof(a_i8).name == 'i8'
	a_i16 :: i16(1)
	assert $typeof(a_i16).name == 'i16'
	a_i32 :: i32(1)
	assert $typeof(a_i32).name == 'i32'
	a_i64 :: i64(1)
	assert $typeof(a_i64).name == 'i64'
	a_u8 :: u8(1)
	assert $typeof(a_u8).name == 'u8'
	a_u16 :: u16(1)
	assert $typeof(a_u16).name == 'u16'
	a_u32 :: u32(1)
	assert $typeof(a_u32).name == 'u32'
	a_u64 :: u64(1)
	assert $typeof(a_u64).name == 'u64'
	a_f32 :: f32(1)
	assert $typeof(a_f32).name == 'f32'
	a_f64 :: f64(1)
	assert $typeof(a_f64).name == 'f64'
	a_int :: int(1)
	assert $typeof(a_int).name == 'int'
	a_isize :: isize(1)
	assert $typeof(a_isize).name == 'isize'
	a_usize :: usize(1)
	assert $typeof(a_usize).name == 'usize'
}

fn test_cast_expr_with_variable_arg() {
	// `b :: i16(a)` makes `b` `i16`, no matter what declared type of `a` is
	a1 :u8: 12
	b1 :: i16(a1)
	assert $typeof(a1).name == 'u8'
	assert $typeof(b1).name == 'i16'
	assert b1 == 12
	a2 :i32: 5
	b2 :: u32(a2)
	assert $typeof(a2).name == 'i32'
	assert $typeof(b2).name == 'u32'
	assert b2 == 5
	a3 :u32: 7
	b3 :: f64(a3)
	assert $typeof(a3).name == 'u32'
	assert $typeof(b3).name == 'f64'
	assert b3 == 7.0
}

fn test_cast_to_reference_types() {
	a_void :: &void(0)
	assert $typeof(a_void).name == '&void'
	a_u8 :: &u8(0)
	assert $typeof(a_u8).name == '&u8'
	a_i32 :: &i32(0)
	assert $typeof(a_i32).name == '&i32'
}

fn test_cast_in_infix_expr_to_type() {
	// The leftmost cast in an arithmetic expression determines the declared type
	a1 :: i32(666) + 1
	assert $typeof(a1).name == 'i32'
	assert a1 == 667
	a2 :: i32(666) + 1 - 1 * 1
	assert $typeof(a2).name == 'i32'
	assert a2 == 666
	a3 :: u16(10) + 5
	assert $typeof(a3).name == 'u16'
	assert a3 == 15
	a4 :: f32(1.5) * 2.0
	assert $typeof(a4).name == 'f32'
	assert a4 == 3.0
}
