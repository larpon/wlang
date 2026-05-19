struct Item {
	name string
}

fn (items []Item) insert(i int, item Item) {
	println('user insert called')
}

fn main() {
	arr := []Item{}
	arr << Item{name: 'x'}
	println(arr.len)
}
