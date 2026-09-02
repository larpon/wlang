struct Key {
	x int
	y int
}

fn main() {
	m := #[Key]string{}
	m[Key{x: 1, y: 2}] = 'a'
	m[Key{x: 3, y: 4}] = 'b'

	assert m.len == 2
	assert m[Key{x: 1, y: 2}] == 'a'
	assert m[Key{x: 3, y: 4}] == 'b'
	assert Key{x: 1, y: 2} in m
	assert Key{x: 9, y: 9} !in m

	m[Key{x: 1, y: 2}] = 'c'
	assert m.len == 2
	assert m[Key{x: 1, y: 2}] == 'c'
}
