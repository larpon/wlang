struct Point {
  x int
  y int
}

fn (p Point) sum() int {
  return p.x + p.y
}

fn make_point(x int, y int) Point {
  return Point{x: x, y: y}
}
