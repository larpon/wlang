fn foo() {
	if true {
		if true {
			continue
		}
	}
}

fn main() {
	foo()
}
