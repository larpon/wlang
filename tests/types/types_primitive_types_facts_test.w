$test {
	backends: c, jit // TODO: too slow for the VM
}

$load './types_test_helpers.w'

fn test_basic_inferred_types() {
	expect_types('a :: 1', [TypeCheck{ident: 'a', expected_type_ident: 'int'}])
	expect_types('a :: 1; b :: 2.0', [
		TypeCheck{ident: 'a', expected_type_ident: 'int'},
		TypeCheck{ident: 'b', expected_type_ident: 'f64'},
	])
	expect_types('a :: false; b :: true', [
		TypeCheck{ident: 'a', expected_type_ident: 'bool'},
		TypeCheck{ident: 'b', expected_type_ident: 'bool'},
	])
}

fn test_basic_types() {
	expect_types('a :i8: 1', [TypeCheck{ident: 'a', expected_type_ident: 'i8'}])
	expect_types('a :u8: 1', [TypeCheck{ident: 'a', expected_type_ident: 'u8'}])
	expect_types('a :i16: 1', [TypeCheck{ident: 'a', expected_type_ident: 'i16'}])
	expect_types('a :u16: 1', [TypeCheck{ident: 'a', expected_type_ident: 'u16'}])
	expect_types('a :i32: 1', [TypeCheck{ident: 'a', expected_type_ident: 'i32'}])
	expect_types('a :u32: 1', [TypeCheck{ident: 'a', expected_type_ident: 'u32'}])
	expect_types('a :i64: 1', [TypeCheck{ident: 'a', expected_type_ident: 'i64'}])
	expect_types('a :u64: 1', [TypeCheck{ident: 'a', expected_type_ident: 'u64'}])
	expect_types('a :f32: 1', [TypeCheck{ident: 'a', expected_type_ident: 'f32'}])
	expect_types('a :f64: 1', [TypeCheck{ident: 'a', expected_type_ident: 'f64'}])
	expect_types('a :int: 1', [TypeCheck{ident: 'a', expected_type_ident: 'int'}])
	expect_types('a :isize: 1', [TypeCheck{ident: 'a', expected_type_ident: 'isize'}])
	expect_types('a :usize: 1', [TypeCheck{ident: 'a', expected_type_ident: 'usize'}])
	expect_types('a :bool: true', [TypeCheck{ident: 'a', expected_type_ident: 'bool'}])
	expect_types('a :char: 0', [TypeCheck{ident: 'a', expected_type_ident: 'char'}])
	expect_types('a :rune: `a`', [TypeCheck{ident: 'a', expected_type_ident: 'rune'}])
	expect_types('a :rune: `🌎`', [TypeCheck{ident: 'a', expected_type_ident: 'rune'}])
}
