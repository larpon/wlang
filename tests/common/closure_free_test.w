struct Pt {
	x int
	s string
}

alias Counted = fn () int

// test custom `free` method of fn type called by `f.free()`
fn (c Counted) free() {
	freed_value = c()
}

freed_value := 0

fn seven() int {
	return 7
}

fn plus_one(x int) int {
	return x + 1
}

fn make_adder(n int) fn (int) int {
	return fn [n](y int) int {
		return n + y
	}
}

fn test_free_after_use() {
	add := make_adder(5)
	assert add(1) == 6
	add.free()
}

fn test_free_of_fn_without_captures_does_nothing() {
	f := plus_one
	f.free()
	assert f(1) == 2
	g := fn(x int) int {
		return x * 2
	}
	g.free()
	assert g(2) == 4
}

fn test_free_leaves_other_closures() {
	a := make_adder(1)
	b := make_adder(2)
	a.free()
	assert b(1) == 3
	b.free()
}

fn test_free_many() {
	sum := 0
	for i := 0; i < 5000; i++ {
		p := Pt{x: i, s: 'a'}
		f := fn [p, &sum]() {
			sum += p.x
		}
		f()
		f.free()
	}
	assert sum == 12497500
}

fn test_free_by_ref_capture_keeps_the_variable() {
	x := 1
	inc := fn [&x]() {
		x++
	}
	inc()
	inc.free()
	assert x == 2
}

fn test_free_method_of_fn_type() {
	f :Counted: seven
	f.free()
	assert freed_value == 7
	assert f() == 7
}
