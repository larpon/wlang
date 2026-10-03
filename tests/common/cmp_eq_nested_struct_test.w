$import cmp

enum Grade {
	low
	high
}

struct Deep {
	s string
	f f64
	g Grade
}

struct Nest {
	deep Deep
	n    int
	p    &int
}

fn test_nested_struct_equality() {
	x := 5
	y := 5
	n1 := Nest{deep: Deep{s: 'hi', f: 1.5, g: Grade.high}, n: 3, p: &x}
	n2 := Nest{deep: Deep{s: 'hi', f: 1.5, g: Grade.high}, n: 3, p: &x}
	assert cmp.eq(n1, n2)

	diff_str := Nest{deep: Deep{s: 'ho', f: 1.5, g: Grade.high}, n: 3, p: &x}
	assert !cmp.eq(n1, diff_str)

	diff_enum := Nest{deep: Deep{s: 'hi', f: 1.5, g: Grade.low}, n: 3, p: &x}
	assert !cmp.eq(n1, diff_enum)

	// `&T` fields compare by address
	diff_ptr := Nest{deep: Deep{s: 'hi', f: 1.5, g: Grade.high}, n: 3, p: &y}
	assert !cmp.eq(n1, diff_ptr)

	// floats should be IEEE NaN != NaN, +0.0 == -0.0
	nan := 0.0 / 0.0
	f1 := Deep{s: 'a', f: nan, g: Grade.low}
	f2 := Deep{s: 'a', f: nan, g: Grade.low}
	assert !cmp.eq(f1, f2)
	z1 := Deep{s: 'a', f: 0.0, g: Grade.low}
	z2 := Deep{s: 'a', f: -0.0, g: Grade.low}
	assert cmp.eq(z1, z2)

	println('ok')
}
