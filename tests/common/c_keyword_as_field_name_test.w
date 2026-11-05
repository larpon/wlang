struct Flags {
	signed   bool
	register int
	volatile f64 = 1.5
}

fn test_c_keyword_as_field_name() {
	f :: Flags{signed: true, register: 7}
	assert f.signed == true
	assert f.register == 7
	assert f.volatile == 1.5
	println(f.signed)
	println(f.register)
	println(f.volatile)
}
