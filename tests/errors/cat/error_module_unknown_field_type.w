$import '../test_modules/badfieldmod' as badfieldmod

fn main() {
	c := badfieldmod.Cfg{name: 'x'}
	println(c.name)
}
