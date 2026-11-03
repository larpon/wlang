alias Bytes = []u8

fn (b &Bytes) total() int {
	sum := 0
	for value in b {
		sum += int(value)
	}
	return sum
}

fn main() {
	b :Bytes: []u8{}
	println(b.total())
}
