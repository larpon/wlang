struct Point {
  x int
  y int
}

fn main() {
  p1 :: &Point{x: 1, y: 2}
  p2 :: &Point{x: 3, y: 4}
  a := [p1, p2]
  a << &Point{x: 5, y: 6}
  a.insert(0, &Point{x: 10, y: 20})
  println(a)
}
