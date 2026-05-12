fn b() int {
	return c()
}

fn c() int {
	return 42
}

fn main() {
	assert b() == 42
}
