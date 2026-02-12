struct Point {
  x int
  y int
}

fn (p Point) sum() int {
  return p.x + p.y
}

fn main() {
  p :: Point{}
  p.x = 3
  p.y = 7
  println(p.sum())
}
