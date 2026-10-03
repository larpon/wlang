$import './test_modules/loadpolymod' as loadpolymod

fn test_load_poly_struct_method() {
	b := loadpolymod.Box.<int>{
		v: 3
	}
	assert b.get() == 3
	s := loadpolymod.Box.<string>{
		v: 'x'
	}
	assert s.get() == 'x'
	println('ok')
}
