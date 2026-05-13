struct OneField {
	x int
}

fn main() {
	a := []OneField{}
	a << OneField{x: 7}
	assert a[0].x == 7
}
