c_extra :[6]u8: [`x`, `X`, `o`, `O`, `_`, `.`]
c_signs :[2]u8: [`+`, `-`]

fn main() {
	assert `X` in c_extra
	assert `.` in c_extra
	assert `q` !in c_extra

	assert `+` in c_signs
	assert `-` in c_signs
	assert `*` !in c_signs
}
