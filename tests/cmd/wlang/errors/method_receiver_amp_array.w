// w:fmt off
struct Item {
	weight f32
}

fn (items &[]Item) count() int {
	return items.len
}

fn main() {
	items := []Item{}
	items << Item{}
	println(items.count())
}
