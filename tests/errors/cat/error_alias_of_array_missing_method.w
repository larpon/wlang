alias Bytes = []u8

fn main() {
	b := Bytes([]u8{})
	s := b.copy()
	println(s)
}
