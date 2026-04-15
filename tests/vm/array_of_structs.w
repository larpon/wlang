struct Point {
  x int
  y int
}

fn main() {
  // Init with struct literals
  a := [Point{x: 1, y: 2}, Point{x: 3, y: 4}]
  assert a.len == 2

  // Push via <<
  a << Point{x: 5, y: 6}
  assert a.len == 3

  // Pop returns the element value directly
  popped := a.pop()
  assert a.len == 2
  assert popped.x == 5
  assert popped.y == 6

  // Delete first element (shifts remaining left)
  a.delete(0)
  assert a.len == 1

  // Insert at position 0
  a.insert(0, Point{x: 10, y: 20})
  assert a.len == 2

  println(a)
}
