struct Inner {
	n int
}

struct Od {
	v int
	i Inner
}

struct OdTriple {
	fa [3]Od
}

enum Color {
	red
	blue
}

fn test_nested_fixed_array_equality() {
	a := [2]int{}
	b := [2]int{}
	assert a == b
	a[1] = 3
	assert a != b

	f1 := [2]Od{init: Od{v: 1, i: Inner{n: 2}}}
	f2 := [2]Od{init: Od{v: 1, i: Inner{n: 2}}}
	assert f1 == f2
	f2[0].v = 9
	assert f1 != f2

	o1 := [2]Od{}
	o2 := [2]Od{}
	assert o1 == o2

	s1 := [2]string{init: 'x'}
	s2 := [2]string{init: 'x'}
	assert s1 == s2

	c1 := [2]Color{init: .blue}
	c2 := [2]Color{init: .blue}
	assert c1 == c2
	c2[1] = Color.red
	assert c1 != c2

	n1 := [2][2]int{init: [2]int{init: 5}}
	n2 := [2][2]int{init: [2]int{init: 5}}
	assert n1 == n2

	h1 := OdTriple{fa: [3]Od{init: Od{v: 7}}}
	h2 := OdTriple{fa: [3]Od{init: Od{v: 7}}}
	assert h1 == h2
	h2.fa[2].v = 8
	assert h1 != h2

	arr := [3]Od{init: Od{v: 7}}
	assert Od{v: 7} in arr

	println('ok')
}
