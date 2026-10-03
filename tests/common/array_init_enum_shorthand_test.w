enum Aa {
	xx
	yy
	ww
}

enum Bb {
	xx
	zz
}

fn test_array_init_enum_shorthand() {
	arr := [3]Aa{.xx, .yy, .ww}
	assert arr[0] == Aa.xx
	assert arr[1] == Aa.yy
	assert arr[2] == Aa.ww

	dyn := []Aa{len: 2, init: .yy}
	assert dyn[0] == Aa.yy
	assert dyn[1] == Aa.yy

	k := Aa.yy
	assert k in [3]Aa{.xx, .yy, .ww}
	assert Bb.zz in [2]Bb{.xx, .zz}
	assert Aa.xx !in [2]Aa{.yy, .yy}

	short := [Aa.yy, .xx, .ww, .xx]
	assert short[0] == Aa.yy
	assert short[1] == Aa.xx
	assert short[2] == Aa.ww
	assert short[3] == Aa.xx
	assert k in [Aa.yy, .xx, .ww]
	assert Bb.xx !in [Bb.zz, .zz, .zz]
}
