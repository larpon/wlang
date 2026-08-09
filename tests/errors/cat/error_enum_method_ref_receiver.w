enum Color {
	red
	green
}

fn (c &Color) label() string {
	return match c {
		.red { 'red' }
		.green { 'green' }
	}
}

fn main() {
	c := Color.red
	println(c.label())
}
