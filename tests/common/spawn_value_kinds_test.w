struct Point {
	x int
	y int
}

fn make_string(n int) string {
	return 'n=${n}'
}

fn make_point(n int) Point {
	return Point{x: n, y: n * 2}
}

fn make_array(n int) []int {
	out := []int{cap: n}
	for i in 0..n {
		out << i
	}
	return out
}

fn make_float(n int) f64 {
	return f64(n) / 2.0
}

fn test_spawn_value_kinds() {
	ts := spawn make_string(7)
	assert ts.wait() == 'n=7'

	tp := spawn make_point(3)
	p := tp.wait()
	assert p.x == 3
	assert p.y == 6

	ta := spawn make_array(4)
	arr := ta.wait()
	assert arr.len == 4
	assert arr[3] == 3

	tf := spawn make_float(5)
	assert tf.wait() == 2.5
}
