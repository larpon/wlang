// w:fmt off
enum Color {
	red
	green
	blue
}

fn main() {
	arr := [3]Color{Color.red, .green, Color.blue}
	dyn := []Color{len: 2, init: Color.green}
	fix := [2]Color{init: Color.blue}
	short := [Color.red, Color.green, Color.blue]
	mixed := [Color.red, Color.green, .blue]
	assert arr[0] == Color.red
	assert dyn[0] == fix[0] || short[0] == mixed[0]
}
