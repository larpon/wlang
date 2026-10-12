struct Slot {
	p &void
}

$if @backend.c {
	fn (s &Slot) set(x &&void, y isize) {
		if y != 0 {
			*x = &void(y)
		}
		s.p = *x
	}

	fn st_in_if(x &&void, y isize) {
		*x = &void(y)
	}
} $else {
	fn (s &Slot) set(x &&void, y isize) {
		if y != 0 {
			*x = &void(y)
		}
		s.p = *x
	}

	fn st_in_if(x &&void, y isize) {
		*x = &void(y)
	}
}

fn test_fn_in_top_level_comptime_if_stores_whole_pointer() {
	p := &void(nil)
	st_in_if(&p, isize(-1))
	assert isize(p) == -1
}

fn test_method_in_top_level_comptime_if_stores_whole_pointer() {
	s := Slot{}
	p := &void(nil)
	s.set(&p, isize(-1))
	assert isize(p) == -1
	assert isize(s.p) == -1
}
