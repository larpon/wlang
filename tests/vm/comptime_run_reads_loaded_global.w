$load './loaded_cell_store.w'

fn seven_fn() int {
	return 7
}

seven :: $run seven_fn()

fn main() {
	assert seven == 7
	assert reader() == 0
	cells << Cell{n: 3}
	assert reader() == 3
}
