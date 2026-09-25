struct Counter {
	calls int
}

struct Holder {
	items []int
}

fn make(c &Counter) Holder {
	c.calls++
	return Holder{
		items: [1, 2, 3]
	}
}

fn copy_items(c &Counter) []int {
	return make(c).items.clone()
}

fn main() {
	c := Counter{}
	items := copy_items(&c)
	make(&c).items.clear()
	assert c.calls == 2
	println('${items} ${c.calls}')
}
