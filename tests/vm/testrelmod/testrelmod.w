fn answer() int {
	return 42
}

// NOTE: Added to test clashes against `mem.Allocator`
struct Allocator {
  tag int
}

enum Mode {
  one
  two
  three
}

fn mode_value(m Mode) int {
  return int(m)
}

struct Point {
  x int
  y int
}

alias Origin = Point

fn (o Origin) sum() int {
  return o.x + o.y
}

alias Flag = Mode

fn (f Flag) is_one() bool {
  return f == Flag.one
}

alias U32s = []u32

fn (u U32s) total() int {
  return u.len
}

alias Points = []Point

fn (p Points) head_x() int {
  return p[0].x
}

alias Triple = [3]int

fn (t Triple) first() int {
  return t[0]
}
