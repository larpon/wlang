fn count() int {
	return 3
}

c_count :: $run count()

fn first_value() int {
	return 7
}

c_first_value :: $run first_value()

struct Grid {
	cells [c_count]int
	name  string
}

alias Row = [c_count]u8

enum Level {
	low = c_first_value
	high
}

totals := [c_count]f64{}

fn (r [c_count]int) total() int {
	sum := 0
	for value in r {
		sum += value
	}
	return sum
}

fn make_row() Row {
	return Row{}
}

fn body_only_len() int {
	values := [c_count * 2]i64{}
	return values.len
}

fn test_struct_field_len_from_comptime_run() {
	g := Grid{
		name: 'g'
	}
	assert g.cells.len == 3
	g.cells[2] = 5
	assert g.cells[2] == 5
	assert $sizeof(Grid) >= 3 * $sizeof(int)
}

fn test_alias_len_from_comptime_run() {
	row := make_row()
	assert row.len == 3
}

fn test_enum_value_from_comptime_run() {
	assert int(Level.low) == 7
	assert int(Level.high) == 8
}

fn test_global_len_from_comptime_run() {
	assert totals.len == 3
}

fn test_method_receiver_len_from_comptime_run() {
	r := [c_count]int{1, 2, 3}
	assert r.total() == 6
}

fn test_body_only_len_from_comptime_run() {
	assert body_only_len() == 6
}

fn test_comptime_if_with_comptime_run() {
	$if c_count == 3 {
		assert true
	} $else {
		assert false
	}
}
