pub struct Quad {
	octets [4]u8
}

pub fn make_quad() Quad {
	q := Quad{
		octets: [127, 0, 0, 1] // dynamic array syntax, but value becomes fixed-size
	}
	return q
}
