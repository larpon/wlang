struct Store {
	items []int
}

fn grow(store Store) {
	store.items << 1
}

fn main() {
	grow(Store{})
}
