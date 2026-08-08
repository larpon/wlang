// w:fmt off
one_per_line := [
	1,
	2,
	3,
	4,
	5,
	6,
	7,
	8,
]

ragged_rows :: [
	10, 20, 30,
	40,
	50, 60,
]

even_rows := [
	1, 2,
	3, 4,
	5, 6,
]

generated :: [8]u16{
	0,
	7,
	9,
	11,
	13,
	15,
	17,
	19,
}

// a column of non-numbers is a list the author laid out, not a table
bitmap :: [4]string{
	'X...X',
	'.X.X.',
	'..X..',
	'.X.X.',
}
