// w:fmt off
struct Point {
  x int
  y int
}

fn (a &Point) ==(b &Point) bool {
return a.x == b.x && a.y == b.y
}

fn (a &Point) <  (b &Point) bool {
  return a.x < b.x
}

fn (a &Point) >= (b &Point) bool {
	return a.x >= b.x
}

fn main() {
	p := Point{x: 1, y: 2}
	_ = p
}
