struct Conf {
	name string
	tags []string
}

conf :: Conf{name: 'w'}

fn main() {
	assert conf.name == 'w'
	assert conf.tags.len == 0
	println(conf.name)
	println(conf.tags.len.str())
}
