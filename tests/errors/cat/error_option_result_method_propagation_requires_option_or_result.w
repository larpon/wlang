// w:fmt off
struct St {
	v int
}
fn (s St) maybe() !int {
	return s.v
}
fn f() int {
	s := St{v: 1}
	x := s.maybe()!
}
fn main() {
	y := f()
}
