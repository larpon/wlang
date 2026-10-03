struct Conf {
	name string
	tags []string
}

conf :: Conf{name: 'w'}

fn test_top_level_const_struct_with_array_field() {
	assert conf.name == 'w'
	assert conf.tags.len == 0
	println(conf.name)
	println(conf.tags.len.str())
}
