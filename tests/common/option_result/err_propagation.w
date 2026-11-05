fn can_error() !int {
	return 5
}

fn wrap() !int {
	x :: can_error()!
	return x
}

fn main() {
	y :: wrap() or { 0 }
	assert y == 5
}
