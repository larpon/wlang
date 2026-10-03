$import mem

struct Pt {
	x int
	y int
}

union Word {
	i int
	b [4]u8
}

enum Color {
	red
	green
}

fn (p &Pt) sum() int {
	return p.x + p.y
}

fn (p &Pt) bump() {
	p.x = p.x + 1
}

fn test_struct_pointer_index_element() {
	raw := &Pt(mem.malloc(u64(2 * $sizeof(Pt))))
	raw[0] = Pt{x: 1, y: 2}
	raw[1] = Pt{x: 10, y: 20}

	// fields
	assert raw[0].x == 1
	assert raw[1].y == 20

	// method calls
	assert raw[0].sum() == 3
	assert raw[1].sum() == 30
	raw[0].bump()
	assert raw[0].x == 2

	// assign keeps element type
	first := raw[0]
	assert first.sum() == 4

	// deref
	pp := &raw
	inner := pp[0]
	assert inner[1].x == 10
	mem.free(raw)

	// union
	words := &Word(mem.malloc(u64(2 * $sizeof(Word))))
	words[0] = Word{i: 0}
	words[0].b[1] = u8(1)
	assert words[0].i == 256
	mem.free(words)

	// enum
	colors := &Color(mem.malloc(u64(2 * $sizeof(Color))))
	colors[0] = Color.green
	colors[1] = Color.red
	assert colors[0] == Color.green
	assert colors[1] == Color.red
	mem.free(colors)

	// pointer
	fixed := [3]int{}
	fixed[1] = 5
	pf := &fixed
	assert pf[1] == 5
}
