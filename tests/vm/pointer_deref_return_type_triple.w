fn foo(x &&&int) &&&int {
	return x
}

fn main() {
	a := 42
	r := foo(&a)
	assert r != nil
	assert u64(r) != 42
}
