$import time

struct Point {
	x int
	y int
}

alias Pt = Point

fn make_pt() &Pt {
	return &Pt{x: 5}
}

fn test_heap_init_of_module_type_and_struct_alias() {
	sw := &time.StopWatch{}
	assert sw.start_ns == 0
	mem.free(sw)

	p := &Pt{x: 1, y: 2}
	assert p.x + p.y == 3
	mem.free(p)

	q := make_pt()
	assert q.x == 5
	mem.free(q)
}
