enum Aa {
	xx
	yy
}

enum Bb {
	xx
	zz
}

fn main() {
	arr := [2]Aa{.xx, .yy}
	assert arr[0] == Aa.xx
	assert arr[1] == Aa.yy

	dyn := []Aa{len: 2, init: .yy}
	assert dyn[0] == Aa.yy
	assert dyn[1] == Aa.yy

	k := Aa.yy
	assert k in [2]Aa{.xx, .yy}
	assert Bb.zz in [2]Bb{.xx, .zz}
	assert Aa.xx !in [2]Aa{.yy, .yy}
}
