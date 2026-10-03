struct Thunks {
	obj     &void
	set_    fn (obj &void, v int) void
	get_    fn (obj &void) int
	double_ fn (obj &void) int
}

struct Cell {
	v int
}

fn make_thunks(c &Cell) Thunks {
	return Thunks{
		obj:     c
		set_:    fn(obj &void, v int) {
			(&Cell(obj)).v = v
		}
		get_:    fn(obj &void) int {
			return (&Cell(obj)).v
		}
		double_: fn(obj &void) int {
			return (&Cell(obj)).v * 2
		}
	}
}

fn test_struct_fn_fields_and_literals() {
	c := &Cell{}
	t := make_thunks(c)
	t.set_(t.obj, 21)
	assert t.get_(t.obj) == 21
	assert t.double_(t.obj) == 42
	println('ok')
}
