enum Color {
	red
	green
}

enum Shape {
	box
	ball
}

fn main() {
	c := Color.red
	assert c != Shape.box
}
