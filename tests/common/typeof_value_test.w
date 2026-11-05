struct Point {
	x int
	y f64
}

struct Wrap.<$T> {
	v $T
}

fn make_wrap(v $T) Wrap.<$T> {
	return Wrap.<$T>{
		v: v
	}
}

fn test_typeof_value() {
	p := Point{}
	assert $typeof(p).name == 'Point'
	assert $typeof(p.y).name == 'f64'
	assert $typeof(p).size == $sizeof(Point)
	n := 3
	assert $typeof(&n).name == '&int'
	a := [1, 2]
	assert $typeof(a).name == '[]int'
	w := make_wrap(1.5)
	assert $typeof(w).name == 'Wrap_f64'
	ch := chan int{cap: 2}
	assert $typeof(ch).name == 'chan int'
	ti :: $typeof(ch)
	assert ti.name == 'chan int'
}
