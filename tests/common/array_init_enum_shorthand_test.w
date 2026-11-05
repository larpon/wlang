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
	arr :: [3]Aa{.xx, .yy, .ww}
	assert arr[0] == .xx
	assert arr[1] == .yy
	assert arr[2] == .ww

	dyn :: []Aa{len: 2, init: .yy}
	assert dyn[0] == .yy
	assert dyn[1] == .yy

	k :: Aa.yy
	assert k in [3]Aa{.xx, .yy, .ww}
	assert Bb.zz in [2]Bb{.xx, .zz}
	assert Aa.xx !in [2]Aa{.yy, .yy}

	short :: [Aa.yy, .xx, .ww, .xx]
	assert short[0] == .yy
	assert short[1] == .xx
	assert short[2] == .ww
	assert short[3] == .xx
	assert k in [.yy, .xx, .ww]
	assert Bb.xx !in [.zz, .zz, .zz]
}
