struct Point {
	f1 int = 10
	f2 int = 20
}

fn test_struct_multiple_instances_in_fn_main() {
	a :: Point{}
	b :: Point{f2: 99}
	c :: Point{f1: 42, f2: 43}
	println(a.f1)
	println(b.f2)
	println(c.f1)
	assert a.f1 == 10
	assert a.f2 == 20
	assert b.f1 == 10
	assert b.f2 == 99
	assert c.f1 == 42
	assert c.f2 == 43
}
