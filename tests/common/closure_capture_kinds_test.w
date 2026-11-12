struct Quad {
	a i64
	b i64
	c i64
	d f64
}

fn find(xs []int, k int) ?int {
	for x in xs {
		if x == k {
			return x
		}
	}
	return none
}

fn parse(s string) !int {
	if s == '' {
		return error('empty')
	}
	return int(s.len)
}

fn mk_quad(base i64) fn (i64, f64) Quad {
	return fn [base](k i64, f f64) Quad {
		return Quad{
			a: base
			b: base + k
			c: base * k
			d: f * 2.0
		}
	}
}

fn mk_many(off int) fn (int, int, int, int, int, int, int, int, f64, f64, f64, f64, f64, f64, f64, f64, f32, f64) f64 {
	return fn [off](a int, b int, c int, d int, e int, f int, g int, h int, x1 f64, x2 f64, x3 f64, x4 f64, x5 f64, x6 f64, x7 f64, x8 f64, y f32, z f64) f64 {
		return f64(off + a + b + c + d + e + f + g + h) + x1 + x2 + x3 + x4 + x5 + x6 + x7 + x8 + f64(y) + z
	}
}

fn counter(start int) fn (int) fn () int {
	return fn [start](step int) fn () int {
		return fn [start, step]() int {
			return start + step
		}
	}
}

fn compose(f fn (int) int, g fn (int) int) fn (int) int {
	return fn [f, g](x int) int {
		return g(f(x))
	}
}

fn local_closure(a int) int {
	f :: fn [a](b int) int {
		return a * b
	}
	return f(3)
}

fn test_struct_return() {
	q := mk_quad(10)(3, 1.25)
	assert q.a == 10
	assert q.b == 13
	assert q.c == 30
	assert q.d == 2.5
}

fn test_many_params() {
	assert mk_many(1000)(1, 2, 3, 4, 5, 6, 7, 8, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, 0.5, f32(0.25), 0.125) == 1040.375
}

fn test_nested_and_closure_args() {
	assert counter(5)(7)() == 12
	k := 3
	add_k := fn [k](x int) int {
		return x + k
	}
	assert compose(compose(add_k, add_k), fn [k](x int) int {
		return x * k
	})(1) == 21
	assert local_closure(5) == 15
}

fn test_captures_are_copies() {
	n := 3
	f := fn [n](x int) int {
		return x + n
	}
	n = 1000
	assert f(1) == 4
	assert n == 1000
}

fn test_capture_sources() {
	xs := [4, 5, 6]
	fs := []fn () int{}
	for x in xs {
		f := fn [x]() int {
			return x * 10
		}
		fs << f
	}
	for i in 0..2 {
		f := fn [i]() int {
			return i + 100
		}
		fs << f
	}
	if v := find(xs, 5) {
		f := fn [v]() int {
			return v + 1000
		}
		fs << f
	}
	w := parse('abc') or { -1 }
	fw := fn [w]() int {
		return w
	}
	fs << fw
	e := parse('') or { -7 }
	fe := fn [e]() int {
		return e
	}
	fs << fe
	got := []int{}
	for f in fs {
		got << f()
	}
	assert got == [40, 50, 60, 100, 101, 1005, 3, -7]
	got.free()
	fs.free()
}

fn test_many_closures() {
	fs := []fn (int) int{}
	for i in 0..5000 {
		f := fn [i](x int) int {
			return x + i
		}
		fs << f
	}
	sum := 0
	for f in fs {
		sum += f(1)
	}
	assert sum == 12502500
	fs.free()
}

fn named_local_closure(a int, s string) string {
	fn [a, s] inner(b int) string {
		return '${s}${a + b}'
	}
	return inner(2)
}

fn test_named_local_closure() {
	assert named_local_closure(40, 'n') == 'n42'
}

fn test_push_fn_literals() {
	n := 2
	fs := []fn (int) int{}
	fs << fn [n](x int) int {
		return x * n
	}
	fs << fn(x int) int {
		return x + 1
	}
	assert fs[0](21) == 42
	assert fs[1](41) == 42
	fs.free()
}
