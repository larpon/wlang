$import './test_modules/testimportstructmod' as sm

struct Pt {
	x int
	y int
}

enum Color {
	red
	green
}

union Val {
	i int
	f f64
}

struct FixedArrayFields {
	fa   [2]Pt
	ints [3]int
	cols [2]Color
	vals [2]Val
	grid [2][2]Pt
	pts  [2]sm.Point
}

fn test_fixed_array_of_structs_as_struct_field() {
	h := FixedArrayFields{}
	assert h.fa[0].x == 0
	assert h.fa[1].y == 0
	assert h.ints[2] == 0
	assert h.cols[0] == Color.red
	assert h.vals[1].i == 0
	assert h.grid[1][1].x == 0
	assert h.pts[0].sum() == 0

	h.fa[0].x = 7
	assert h.fa[0].x == 7
	assert h.fa[1].x == 0

	h2 := FixedArrayFields{
		ints: [1, 2, 3]
	}
	assert h2.ints[0] == 1
	assert h2.fa[0].x == 0
	assert h2.grid[0][0].y == 0
}
