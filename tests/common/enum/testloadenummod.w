enum Direction {
	north
	south
	east
	west
}

fn (d Direction) is_horizontal() bool {
	return d == .east || d == .west
}

fn make_north() Direction {
	return .north
}

fn make_east() Direction {
	return .east
}

fn directions_equal(a Direction, b Direction) bool {
	return a == b
}

fn is_north(d Direction) bool {
	return d == .north
}
