struct Cell {
	n int
}

struct Tag {
	name string
}

cells := []Cell{}
tags := []Tag{}

fn first() int {
	if cells.len == 0 {
		return 0
	}
	c :: cells[0]
	return c.n
}

fn test_read_only_global_struct_array() {
	assert first() == 0
	assert tags.len == 0
	println('ok')
}
