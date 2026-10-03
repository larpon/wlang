$import './test_modules/polycmpmod' as polycmpmod

struct Pt {
	name string
	flag bool
}

fn main() {
	keep := polycmpmod.Pt{x: 1, y: 2}
	assert keep.x == 1
	a := #{'k': Pt{name: 'm', flag: false}}
	b := #{'k': Pt{name: 'm', flag: false}}
	assert a == b
	c := #{'k': Pt{name: 'other', flag: true}}
	assert a != c

	d := #{'k': polycmpmod.Pt{x: 1, y: 2}}
	e := #{'k': polycmpmod.Pt{x: 1, y: 2}}
	assert d == e
	println('${a == b} ${a != c} ${d == e}')
}
