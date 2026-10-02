$load './tables.w'

pub squares :: [u64(1), 4, 9, 16]

pub names := ['a', 'bc']

// squares_len returns `squares.len`.
pub fn squares_len() int {
	return squares.len
}

// name returns `names[i]`.
pub fn name(i int) string {
	return names[i]
}

// names_len returns `names.len`.
pub fn names_len() int {
	return names.len
}

// at returns `squares[i]`.
pub fn at(i int) u64 {
	return squares[i]
}

// lanes_sum returns the sum of a zero `[2][2]Lane` plus `cubes`.
pub fn lanes_sum() u64 {
	l := Lanes{}
	l.a[1][1] = 5
	b := [2][2]Lane{}
	return l.a[1][1] + b[0][1] + cubes[0] + cubes[2]
}
