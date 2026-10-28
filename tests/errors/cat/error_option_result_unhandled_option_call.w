// w:fmt off
struct Res {
	v int
}
fn maybe() ?Res {
	return Res{v: 1}
}
fn main() {
	r := maybe()
}
