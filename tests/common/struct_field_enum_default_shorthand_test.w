enum Color {
	red
	green
}

enum Light {
	off
	green
}

struct Lamp {
	color Color = .green
	light Light = .green
}

union Signal {
	color Color = .green
	light Light
}

fn test_struct_field_enum_default_shorthand_uses_field_type() {
	l := Lamp{}
	assert l.color == Color.green
	assert l.light == Light.green
	assert int(l.color) == 1
}

fn test_union_field_enum_default_shorthand_uses_field_type() {
	s := Signal{}
	assert s.color == Color.green
}
