enum Shape {
	circle
	rectangle
	triangle
}

struct ShapeBox {
	shape Shape
}

fn pick(h ShapeBox) int {
	return match h.shape {
		.circle {
			1
		}
		.rectangle {
			2
		}
		.triangle {
			3
		}
	}
}

fn main() {
	assert pick(ShapeBox{shape: .circle}) == 1
	assert pick(ShapeBox{shape: .rectangle}) == 2
	assert pick(ShapeBox{shape: .triangle}) == 3
}
