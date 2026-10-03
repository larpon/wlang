fn test_array_of_references() {
	x := 42
	p := &x
	a := [p]
	q := a[0]
	assert *q == 42

	b := 7
	c := 9
	pb := &b
	pc := &c
	refs := [pb, pc]
	assert *refs[0] == 7
	assert *refs[1] == 9
}
