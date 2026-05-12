struct P {
	x int
}

fn main() {
	// classical for-loop
	sum_for := 0
	for i := 0; i < 3; i++ {
		p := &P{x: i}
		sum_for = sum_for + p.x
	}
	assert sum_for == 3

	// while-style for-loop
	sum_while := 0
	j := 0
	for j < 3 {
		q := &P{x: j}
		sum_while = sum_while + q.x
		j = j + 1
	}
	assert sum_while == 3

	// nested block
	{
		r := &P{x: 42}
		assert r.x == 42
	}

	// if-expression branches
	cond := true
	if cond {
		s := &P{x: 7}
		assert s.x == 7
	} else {
		s := &P{x: 0}
		assert s.x == 0
	}
}
