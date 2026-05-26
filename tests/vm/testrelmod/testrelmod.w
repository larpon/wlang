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
