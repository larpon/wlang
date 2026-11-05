struct Rec {
	name string
	nums []int
	flag bool
}

struct Grid {
	cells [][]int
}

fn test_struct_array_field_construct_read() {
	r :: Rec{name: 'hi', nums: [1, 2, 3, 4], flag: true}
	assert r.name == 'hi'
	assert r.nums.len == 4
	assert r.nums[3] == 4
	assert r.flag == true

	d :: Rec{name: 'x'}
	assert d.nums.len == 0

	h :: &Rec{nums: [5, 6]}
	assert h.nums.len == 2
	assert h.nums[1] == 6

	g :: Grid{cells: [[1, 2], [3, 4]]}
	assert g.cells.len == 2
	assert g.cells[1][0] == 3
}
