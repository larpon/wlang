$load './loaded_struct_array_cell.w'

cells := []Cell{}

fn first() int {
	if cells.len == 0 {
		return 0
	}
	c :: cells[0]
	return c.n
}
