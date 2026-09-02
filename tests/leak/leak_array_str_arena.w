$import mem

struct Point {
	x int
	y int
}

fn main() {
	arena := mem.make_arena(1024 * 1024)
	al := arena.allocator()
	acc := 0
	push_context {
		context.@allocator = al
		i := 0
		for i < 3000 {
			ints := [i, i + 1, i + 2]
			acc = acc + int(ints.str().len)
			strs := ['a', 'bb', 'ccc']
			acc = acc + int(strs.str().len)
			pts := [Point{x: i, y: i + 1}, Point{x: 0, y: 0}]
			acc = acc + int(pts.str().len)
			fixed := [3]int{i, i + 1, i + 2}
			acc = acc + int(fixed.str().len)
			fixed_strs := [2]string{'a', 'bb'}
			acc = acc + int(fixed_strs.str().len)
			fixed_pts := [2]Point{Point{x: i, y: 1}, Point{x: 0, y: 0}}
			acc = acc + int(fixed_pts.str().len)
			arena.reset()
			i = i + 1
		}
	}
	arena.free()
	assert acc > 0
	println('ok')
}
