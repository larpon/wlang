struct Point {
  x int
  y int
}

alias Points = []Point

fn (p Points) head_x() int {
  return p[0].x
}

fn (p Points) count() int {
  return p.len
}

ps :Points: []Point{}
ps << Point{x: 3, y: 4}
ps << Point{x: 7, y: 8}
assert ps.count() == 2
assert ps.head_x() == 3
