struct Local {
	ptr &void
}

struct Boxed {
	slot &void
}

struct Vec2 {
	x int
	y int
}

pub fn (l Local) to() $T {
	return $to.<T>(l.ptr)
}

pub fn (b Boxed) to() $T {
	return $to.<T>(b.slot)
}

pub fn (a any) to() $T {
	return $to.<T>(a.data)
}

pub fn to(p &void) $T {
	return $to.<T>(p)
}

pub fn (v $T) sum() int {
	return v.x + v.y
}

pub fn (l Local) sum() $T {
	return $to.<T>(l.ptr)
}

fn test_poly_method_same_name_other_receiver() {
	n := 42
	k := 7
	f := 1.5
	l := Local{ptr: &n}
	assert l.to.<int>() == 42
	b := Boxed{slot: &k}
	assert b.to.<int>() == 7
	a := any{type: $typeof(int), data: &k}
	assert a.to.<int>() == 7
	assert to.<int>(&n) == 42
	vec := Vec2{x: 3, y: 4}
	assert vec.sum() == 7
	assert l.sum.<int>() == 42

	lf := Local{ptr: &f}
	assert lf.to.<f64>() == 1.5
	println('${l.to.<int>()} ${b.to.<int>()} ${a.to.<int>()} ${to.<int>(&n)} ${vec.sum()} ${l.sum.<int>()} ${lf.to.<f64>()}')
}
