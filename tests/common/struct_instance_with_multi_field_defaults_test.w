struct Point {
	f1 int = 10
	f2 int = 20
}

fn test_struct_instance_with_multi_field_defaults() {
	p :: Point{}
	println(p.f1)
	println(p.f2)
	assert p.f1 == 10
	assert p.f2 == 20
}
