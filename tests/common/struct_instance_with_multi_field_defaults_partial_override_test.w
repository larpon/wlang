struct Config {
	f1 int = 100
	f2 int = 200
}

fn test_struct_instance_with_multi_field_defaults_partial_override() {
	c :: Config{f2: 999}
	println(c.f1)
	println(c.f2)
	assert c.f1 == 100
	assert c.f2 == 999
}
