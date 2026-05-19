struct Item {
	name string
}

fn (a []Item) push(item Item) {
	println('user push called')
}

fn main() {
	arr := []Item{}
	arr << Item{name: 'x'}
	println(arr.len)
}
