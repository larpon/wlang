c_n :: 2 - 3

struct Sized {
	f [c_n]int
}

fn main() {
	s := Sized{}
	println(s.f.len)
}
