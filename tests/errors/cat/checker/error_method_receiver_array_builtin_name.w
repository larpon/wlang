struct Item {
	name string
}

fn (a []Item) __push(item Item) {
	println('user __push called')
}

fn main() {
	arr := []Item{}
	arr << Item{name: 'x'}
	println(arr.len)
}
