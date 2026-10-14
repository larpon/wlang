$import mem

struct Point {
	x int
	y int
}

fn (p &Point) moved(dx int) Point {
	return Point{
		x: p.x + dx
		y: p.y
	}
}

fn (p &Point) label(al mem.Allocator) string {
	return '${p.x},${p.y}'@(al)
}

fn (a []int) doubled(al mem.Allocator) []int {
	out := []int{len: a.len, @allocator: al}
	for i in 0..a.len {
		out[i] = a[i] * 2
	}
	return out
}

fn test_array_method_call_member_access() {
	arena := mem.make_arena(cap: 65536)
	al :: arena.allocator()

	xs := []int{@allocator: al}
	xs << 1
	xs << 2
	xs << 3

	assert xs.doubled(al).len == 3
	assert xs.clone(al).len == 3

	p := Point{
		x: 1
		y: 2
	}
	assert p.moved(4).x == 5
	assert p.label(al).len == 3

	arena.free()
	assert arena.base == nil
}
