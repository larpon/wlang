fn f() {
	defer {
		println($returned.str())
	}
}

fn main() {
	f()
}
