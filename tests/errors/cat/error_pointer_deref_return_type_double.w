fn foo(x int) &&int {
	return x
}

fn main() {
	r := foo(42)
	assert r == 42
}
