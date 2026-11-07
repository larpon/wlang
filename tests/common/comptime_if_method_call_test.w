struct Point {
	x int
}

fn (p &Point) doubled() int {
	return p.x * 2
}

c_name :: 'wlang'

fn describe(v $T) string {
	ti :: $typeof(T)
	$if ti.has_method('doubled') {
		return 'doubles'
	} $else $if ti.is_array_of('int') {
		return 'ints'
	} $else {
		return ti.name
	}
}

fn test_comptime_if_method_call() {
	assert describe(Point{x: 1}) == 'doubles'
	assert describe([1, 2]) == 'ints'
	assert describe('s') == 'string'
	starts := $if c_name.starts_with('wl') { true } $else { false }
	assert starts
	has_d := $if 'abc'.contains('d') { true } $else { false }
	assert !has_d
}
