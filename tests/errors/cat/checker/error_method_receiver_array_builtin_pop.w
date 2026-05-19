struct Item {
	name string
}

fn (items []Item) pop() Item {
	return Item{name: 'user'}
}

fn main() {
	arr := []Item{}
	arr << Item{name: 'x'}
	println(arr.len)
}
