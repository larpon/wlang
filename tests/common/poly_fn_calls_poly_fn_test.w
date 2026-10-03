struct Pair2 {
	a int
	b int
}

fn twice(a $T) $T {
	return a + a
}

fn combine(p $T, extra $U) int {
	return twice(p.a) + twice(p.b) + twice(extra)
}

fn total(a &$T) int {
	$if $typeof(T).kind == TypeInfoKind.struct {
		sum := 0
		$for f in $typeof(T).fields {
			fv := (*a).$(f.name)
			sum = sum + total(&fv)
		}
		return sum
	} $else {
		return *a
	}
}

struct Inner3 {
	v int
}

struct Outer3 {
	inner Inner3
	n     int
}

fn test_poly_fn_calls_poly_fn() {
	p := Pair2{a: 1, b: 2}
	assert combine(p, 10) == 26
	o := Outer3{inner: Inner3{v: 40}, n: 2}
	assert total(&o) == 42
	println('${combine(p, 10)} ${total(&o)}')
}
