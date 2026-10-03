struct Point {
	x int
	y int
}

fn describe(v any) string {
	return match v.type.kind {
		.primitive { 'primitive ${v.type.name}' }
		.string { 'string' }
		.struct { 'struct ${v.type.name}' }
		else { 'other' }
	}
}

fn test_any_init() {
	x := 42
	iv := any{type: $typeof(int), data: &x}
	assert iv.type.size == 4
	println(describe(iv))
	ip := &int(iv.data)
	assert *ip == 42

	s := 'hello'
	sv := any{type: $typeof(string), data: &s}
	println(describe(sv))

	p := Point{x: 3, y: 4}
	pv := any{type: $typeof(Point), data: &p}
	assert pv.type.size == 8
	println(describe(pv))
	pp := &Point(pv.data)
	assert (*pp).y == 4

	println('${iv.type.name} ${sv.type.name} ${pv.type.name}')
}
