fn can_error() !int {
	return 5
}

fn main() {
	n := can_error() or { 0 }
	assert n == 5
}
