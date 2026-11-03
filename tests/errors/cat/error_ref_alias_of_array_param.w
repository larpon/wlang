alias Bytes = []u8

fn sum(b &Bytes) int {
	return b.len
}

fn main() {
	x :Bytes: []u8{}
	println(sum(&x))
}
