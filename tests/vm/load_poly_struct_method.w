$import './test_modules/loadpolymod' as loadpolymod

fn main() {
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
