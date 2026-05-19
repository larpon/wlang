struct Item {
	name string
}

fn (items []Item) len() int {
	return 0
}

fn main() {
	arr := []Item{}
	arr << Item{name: 'x'}
	println(arr.len)
}
