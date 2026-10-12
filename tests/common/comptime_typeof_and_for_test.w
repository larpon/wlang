struct Point {
	x int
	y f64
}

enum Color {
	red
	green = 5
	blue
}

fn test_comptime_typeof_and_for() {
	ti := $typeof(int)
	assert ti.name == 'int'
	assert ti.size == 4
	assert ti.is_signed
	assert ti.kind == .primitive

	tu := $typeof(u8)
	assert tu.size == 1
	assert !tu.is_signed

	ts := $typeof(string)
	assert ts.name == 'string'
	assert ts.kind == .string
	assert ts.size == 2 * $sizeof(&void) // `str &u8` + `len u32` padded to the pointer alignment

	tp := $typeof(Point)
	assert tp.name == 'Point'
	assert tp.kind == .struct
	assert tp.size == 16

	tc := $typeof(Color)
	assert tc.kind == .enum
	assert tc.size == 4

	$for f in $typeof(Point).fields {
		println('${f.name}:${f.type.name}:${f.offset}:${f.type.size}')
	}

	$for v in $typeof(Color).variants {
		println('${v.name}=${v.value}')
	}

	assert $sizeof(Point) == 16
	assert $sizeof(Color) == 4
	assert $sizeof(string) == 2 * $sizeof(&void)
	assert $sizeof(int) == 4
}
