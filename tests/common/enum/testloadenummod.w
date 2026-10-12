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
	return Direction.north
}

fn make_east() Direction {
	return Direction.east
}

fn directions_equal(a Direction, b Direction) bool {
	return a == b
}

fn is_north(d Direction) bool {
	return d == Direction.north
}
