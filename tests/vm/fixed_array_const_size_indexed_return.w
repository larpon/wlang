n :: 6

fn pick(row int) u8 {
	cr := [n]u8{u8(10), u8(20), u8(30), u8(40), u8(50), u8(60)}
	return cr[row]
}

fn main() {
	assert pick(0) == u8(10)
	assert pick(5) == u8(60)
}
