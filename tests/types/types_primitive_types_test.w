fn test_basic_inferred_types() {
	a1 :: 1
	assert $typeof(a1).name == 'int'
	a2 :: 1
	b2 :: 2.0
	assert $typeof(a2).name == 'int'
	assert $typeof(b2).name == 'f64'
	a3 :: false
	b3 :: true
	assert $typeof(a3).name == 'bool'
	assert $typeof(b3).name == 'bool'
}

fn test_basic_types() {
	a0 :i8: 1
	assert $typeof(a0).name == 'i8'
	a1 :u8: 1
	assert $typeof(a1).name == 'u8'
	a2 :i16: 1
	assert $typeof(a2).name == 'i16'
	a3 :u16: 1
	assert $typeof(a3).name == 'u16'
	a4 :i32: 1
	assert $typeof(a4).name == 'i32'
	a5 :u32: 1
	assert $typeof(a5).name == 'u32'
	a6 :i64: 1
	assert $typeof(a6).name == 'i64'
	a7 :u64: 1
	assert $typeof(a7).name == 'u64'
	a8 :f32: 1
	assert $typeof(a8).name == 'f32'
	a9 :f64: 1
	assert $typeof(a9).name == 'f64'
	a10 :int: 1
	assert $typeof(a10).name == 'int'
	a11 :isize: 1
	assert $typeof(a11).name == 'isize'
	a12 :usize: 1
	assert $typeof(a12).name == 'usize'
	a13 :bool: true
	assert $typeof(a13).name == 'bool'
	a14 :char: 0
	assert $typeof(a14).name == 'char'
	a15 :rune: `a`
	assert $typeof(a15).name == 'rune'
	a16 :rune: `🌎`
	assert $typeof(a16).name == 'rune'
}
