$import mem

struct Pt {
	x int
	y int
}

struct Ops {
	arr  fn (int, mem.Allocator) []int
	name fn () string
	pt   fn (int) Pt
}

fn (p &Pt) sum() int {
	return p.x + p.y
}

fn make_arr(n int, al mem.Allocator) []int {
	a := []int{cap: 2, @allocator: al}
	a << n
	a << (n + 1)
	return a
}

fn make_name() string {
	return 'wlang'
}

fn make_pt(n int) Pt {
	return Pt{
		x: n
		y: n * 2
	}
}

fn test_member_access_on_fn_value_call() {
	arena := mem.make_arena(cap: 65536)
	al :: arena.allocator()

	f := make_arr

	x := f(1, al)
	assert x.len == 2
	assert f(1, al)[0] == 1

	assert f(1, al).len == 2

	g := make_name
	assert g().len == 5

	h := make_pt
	assert h(2).x == 2
	assert h(2).sum() == 6

	o := Ops{
		arr:  make_arr
		name: make_name
		pt:   make_pt
	}
	assert o.arr(1, al).len == 2
	assert o.name().len == 5
	assert o.pt(3).y == 6
	assert o.pt(3).sum() == 9

	arena.free()
	assert arena.base == nil
}
