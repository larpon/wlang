$load './loaded_struct_array_store.w'

fn main() {
	assert first() == 0
	cells << Cell{n: 3}
	assert first() == 3
	println('${first()}')
}
