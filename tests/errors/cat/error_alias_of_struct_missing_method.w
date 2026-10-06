struct Point {
	x int
}

alias Pos = Point

fn main() {
	p := Pos{
		x: 1
	}
	p.nope()
}
