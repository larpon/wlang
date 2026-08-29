alias MyInt = int

@[shadow]
fn (m MyInt) foo() int {
	return 1
}

fn main() {
	m := MyInt(1)
	println(m.foo())
}
