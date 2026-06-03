struct Point {
  x int
}

fn (p Point) area() int {
  return p.x * p.x
}

fn main() {
  p := Point{x: 5}
  z := p.aera()
  println(z)
}
