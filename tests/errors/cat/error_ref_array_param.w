fn sum(b &[]u8) int {
	return b.len
}

fn main() {
	x := []u8{}
	x << u8(1)
	println(sum(&x))
}
