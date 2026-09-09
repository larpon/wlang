// Exercises enum casts in a comptime `$run` call graph
enum Side {
	gb
	de
}

fn side_of(i int) Side {
	return Side(i)
}

fn pick() int {
	return int(side_of(1))
}

baked :: $run pick()

fn main() {
	assert baked == 1
	assert side_of(0) == Side.gb
	assert side_of(1) == Side.de
}
