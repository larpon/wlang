$import './test_modules/cmp' as usercmp

struct CmpPoint {
	name string
	x    int
}

fn test_user_module_named_cmp_and_struct_eq() {
	assert usercmp.answer() == 42
	a :: CmpPoint{
		name: 'a'
		x:    1
	}
	b :: CmpPoint{
		name: 'a'
		x:    1
	}
	assert a == b
}
