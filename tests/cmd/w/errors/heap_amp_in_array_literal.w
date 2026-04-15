struct Point {
  x int
  y int
}

fn main() {
  a := [&Point{x: 1, y: 2}, &Point{x: 3, y: 4}]
  println(a)
}
