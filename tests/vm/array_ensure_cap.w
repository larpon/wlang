fn main() {
	a := []int{}
	a << 1
	a << 2
	before :: a.cap
	assert before >= 2

	a.ensure_cap(64)
	grown :: a.cap
	assert grown >= 64
	assert a.len == 2
	assert a[0] == 1
	assert a[1] == 2

	a.ensure_cap(4)
	assert a.cap == grown
	assert a.len == 2

	i := a.len
	for i < grown {
		a << i
		i = i + 1
	}
	assert a.len == grown
	assert a.cap == grown
	assert a[2] == 2
	assert a[grown - 1] == grown - 1
}
