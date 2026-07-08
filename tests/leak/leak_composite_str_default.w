$import mem

struct Item {
	id    int
	name  string
	ratio f64
	ok    bool
}

fn main() {
	al := mem.default_allocator()
	items := [
		Item{id: 1, name: 'a', ratio: 0.5, ok: true},
		Item{id: 2, name: 'b', ratio: 2.5, ok: false},
	]
	i := 0
	for i < 3000 {
		s1 := items[0].str()
		al.free(s1.str)
		s2 := items.str()
		al.free(s2.str)
		i = i + 1
	}
	items.free()
	println('ok')
}
