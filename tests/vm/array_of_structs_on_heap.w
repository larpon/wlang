struct Point {
  x int
  y int
}

fn main() {
  p1 :: &Point{x: 1, y: 2}
  p2 :: &Point{x: 3, y: 4}

  // Init with vars
  a := [p1, p2]
  assert a.len == 2

  // Direct member access on indexed (heap allocated) element
  assert a[0].x == 1
  assert a[0].y == 2
  assert a[1].x == 3
  assert a[1].y == 4

  // Push via <<
  a << &Point{x: 5, y: 6}
  assert a.len == 3
  assert a[2].x == 5

  // Pop returns the element value directly
  popped := a.pop()
  assert a.len == 2
  assert popped.x == 5
  assert popped.y == 6

  // Delete first element (shifts remaining left)
  a.delete(0)
  assert a.len == 1

  // Insert at position 0
  a.insert(0, &Point{x: 10, y: 20})
  assert a.len == 2

  println(a)
}
