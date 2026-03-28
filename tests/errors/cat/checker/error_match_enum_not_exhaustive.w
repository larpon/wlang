enum Shape {
	circle
	rectangle
	triangle
}

s :: Shape.circle
match s {
	.circle {
		println('circle')
	}
	.rectangle {
		println('rectangle')
	}
}
