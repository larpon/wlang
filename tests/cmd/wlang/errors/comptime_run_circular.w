struct Src {
	n int
}

fn (s Src) get() int {
	return c + s.n
}

fn f() int {
	s := Src{n: 1}
	return s.get()
}

c :: $run f()

fn main() {
	println(c)
}
