$import './test_modules/polyuseropmod' as polyuseropmod

// template `mk` `$T` is declared in module so the we check that comparison is done with the custom `==` defined for it
fn main() {
	a := polyuseropmod.mk(3)
	b := polyuseropmod.mk(u8(3))
	c := polyuseropmod.mk(i64(4))
	assert a == b
	assert !(a == c)
	println(a == b)
	println(a == c)
}
