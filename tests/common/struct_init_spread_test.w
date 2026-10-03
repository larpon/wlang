struct St {
	f1 int
	f2 f32
	f3 string
}

struct Wrap {
	st St
}

struct Def {
	a int = 111
	b int = 222
}

struct A1 {
	x int
	y string
}

struct A2 {
	v f32
}

union Choice {
	a1 A1
	a2 A2
}

fn test_struct_init_spread() {
	st1 := St{f1: 3, f2: 2.0, f3: 'f3'}
	st2 := St{...st1, f3: 'f3-spread'}
	assert st2.f1 == 3
	assert st2.f2 == 2.0
	assert st2.f3 == 'f3-spread'
	assert st1.f3 == 'f3'

	st3 := St{...st2}
	assert st3.f1 == 3
	assert st3.f3 == 'f3-spread'

	wr := Wrap{st: st1}
	st4 := St{...wr.st, f1: 42}
	assert st4.f1 == 42
	assert st4.f2 == 2.0
	assert st4.f3 == 'f3'

	st5 := &St{...st1, f2: 9.0}
	assert st5.f1 == 3
	assert st5.f2 == 9.0
	assert st5.f3 == 'f3'

	d1 := Def{a: 1}
	assert d1.b == 222
	d2 := Def{...d1}
	assert d2.a == 1
	assert d2.b == 222
	d3 := Def{...d1, b: 2}
	assert d3.a == 1
	assert d3.b == 2

	wr2 := Wrap{st: St{f1: 8, f2: 1.5, f3: 'inner'}}
	st6 := St{...wr2.st}
	assert st6.f1 == 8
	assert st6.f2 == 1.5
	assert st6.f3 == 'inner'

	ch := Choice{a1: A1{x: 7, y: 'seven'}}
	a := A1{...ch.a1, y: 'spread'}
	assert a.x == 7
	assert a.y == 'spread'
	ch2 := Choice{a2: A2{v: 2.5}}
	a2 := A2{...ch2.a2}
	assert a2.v == 2.5
}
