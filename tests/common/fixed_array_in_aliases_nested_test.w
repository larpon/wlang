alias Row = [8]u8
alias RowCol = [8]Row

fn test_fixed_array_in_aliases_nested() {
	grid1 := RowCol{}
	assert grid1.len == 8
	assert grid1[0].len == 8
	assert grid1[1][1] == 0
	assert grid1[7][7] == 0

	grid2 := [4][4]int{}
	assert grid2.len == 4
	assert grid2[0].len == 4
	assert grid2[0][0] == 0
	assert grid2[3][3] == 0
}
