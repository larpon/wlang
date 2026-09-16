pub struct Quad {
	octets [4]u8
}

pub fn make_quad() Quad {
	q := Quad{
		octets: [127, 0, 0, 1] // dynamic array syntax, but value becomes fixed-size
	}
	return q
}

struct Pt {
	x int
	y int = 4
}

pub fn local_struct_pad() int {
	a := [4]Pt{}
	a[0] = Pt{
		x: 1
		y: 2
	}
	return a[0].x + a[3].y
}
