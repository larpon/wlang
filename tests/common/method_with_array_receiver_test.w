struct Item {
	weight f32
}

fn (items []Item) count() int {
	return items.len
}

fn (items []Item) total_weight() f32 {
	total := f32(0)
	for i := 0; i < items.len; i++ {
		total = total + items[i].weight
	}
	return total
}

fn (items &[]Item) add_one(w f32) {
	items << Item{weight: w}
}

fn test_method_with_array_receiver() {
	items := []Item{}
	items << Item{weight: 0.5}
	items << Item{weight: 0.25}
	assert items.count() == 2

	assert items.len == 2

	diff := items.total_weight() - 0.75
	assert diff > -0.0001 && diff < 0.0001

	items.add_one(1.0)
	assert items.len == 3
	assert items[2].weight == 1.0
}
