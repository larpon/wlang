struct Pt {
	x int
}

pub fn id(v $T) $T {
	return v
}

pub fn (xs []int) second() int {
	return xs[1]
}

fn test_poly_fn_map_arg() {
	m := #{'k': Pt{x: 3}}
	assert id(m)['k'].x == 3
	assert id(m).len == 1

	assert id(#{'k': 1}).len == 1
	assert id(#{'k': 2})['k'] == 2

	a := [1, 2, 3]
	assert id(a).len == 3
	assert id(a).second() == 2
	assert id('abc').len == 3
	println('${id(m).len} ${id(a).second()} ${id(a).len}')
}
