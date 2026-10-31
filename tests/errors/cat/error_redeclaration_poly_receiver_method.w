fn (r &$T) describe() string {
	return 'first'
}

fn (r &$T) describe() string {
	return 'second'
}

fn main() {
	x := 1
	println(x.describe())
}
