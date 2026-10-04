fn byte_count(a []u8) int {
	return a.len
}

fn main() {
	println(byte_count([1, 300]))
}
