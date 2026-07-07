$import './test_modules/testrelmod' as relmod

enum Pinned {
	a = relmod.Mode.three
	b
	c
}

fn main() {
	assert int(Pinned.a) == 2
	assert int(Pinned.b) == 3
	assert int(Pinned.c) == 4
}
