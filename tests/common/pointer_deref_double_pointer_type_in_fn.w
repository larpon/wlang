// Tests that &&Type parses as a valid parameter type (double pointer deref).
fn foo(x &&int) {}

fn main() {
	a := 42
	pa := &a
	foo(&pa)
}
