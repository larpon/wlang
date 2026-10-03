struct Counter {
	calls int
}

struct ItemList {
	items []int
}

fn make(c &Counter) ItemList {
	c.calls++
	return ItemList{
		items: [1, 2, 3]
	}
}

fn copy_items(c &Counter) []int {
	return make(c).items.clone()
}

fn test_method_on_call_result_field() {
	c := Counter{}
	items := copy_items(&c)
	make(&c).items.clear()
	assert c.calls == 2
	println('${items} ${c.calls}')
}
