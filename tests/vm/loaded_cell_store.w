$load './loaded_cell_struct.w'

cells := []Cell{}

fn reader() int {
	if cells.len == 0 {
		return 0
	}
	c :: cells[0]
	return c.n
}
