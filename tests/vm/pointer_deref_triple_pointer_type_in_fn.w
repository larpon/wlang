// Tests that &&&Type parses as a valid parameter type (triple pointer deref).
fn foo(x &&&int) {
	println(x)
}

fn main() {
	a := 42
	pa := &a
	ppa := &pa
	foo(&ppa)
}
