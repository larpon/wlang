struct Cell {
	v int
}

fn deref(a &$T) $T {
	return *a
}

fn main() {
	x := 41
	assert deref(&x) == 41
	c := Cell{v: 7}
	d := deref(&c)
	assert d.v == 7
	println('${deref(&x)} ${d.v}')
}
