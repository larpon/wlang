enum Color {
	red
	green
	blue
}

fn get_color() Color {
	return .green
}

fn main() {
	c := get_color().red
	println(c)
}
