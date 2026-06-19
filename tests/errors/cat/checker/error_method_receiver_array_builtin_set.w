struct Item {
	name string
}

fn (items []Item) __set(i int, item Item) {
	println('user __set called')
}

fn main() {
	arr := []Item{}
	arr << Item{name: 'x'}
	arr[0] = Item{name: 'y'}
	println(arr.len)
}
