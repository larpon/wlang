struct P {
	x int
}

@[shadow]
fn (p P) foo() int {
	return 1
}

fn main() {
	p := P{x: 1}
	println(p.foo())
}
