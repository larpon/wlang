fn answer() int {
	return 42
}

// NOTE: Added to test clashes against `mem.Allocator`
struct Allocator {
  tag int
}
