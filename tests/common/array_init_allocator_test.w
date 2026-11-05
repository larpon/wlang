$import mem

fn test_array_init_allocator() {
	al :: mem.default_allocator()

	a := []int{cap: 100, len: 10, init: 42, @allocator: al}
	assert a.len == 10
	assert a.cap == 100
	assert a[0] == 42
	assert a[9] == 42

	for i := 0; i < 200; i++ {
		a << i
	}
	assert a.len == 210
	assert a[209] == 199

	d :: []int{len: 4, @allocator: al}
	assert d[0] == 0
	assert d[3] == 0
}
