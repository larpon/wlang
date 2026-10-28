// w:fmt off
struct Box {
	s string
}

fn g() {
}

fn main() {
	b := Box{s: g()}
	println(b.s)
}
