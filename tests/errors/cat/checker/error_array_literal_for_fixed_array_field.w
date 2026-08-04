struct Quad {
	octets [4]u8
}

fn main() {
	q := Quad{
		octets: [1, 2, 3, 4, 5]
	}
	_ := q.octets[0]
}
