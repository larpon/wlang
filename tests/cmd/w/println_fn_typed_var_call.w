fn mk(n int) fn (int) int {
	return fn [n](m int) int {
		return n + n + m
	}
}

fn plain() int {
	return 7
}

fn main() {
	f := mk(10)
	println(f(5))
	println(mk(2)(3))
	g := plain
	println(g())
	x := f(1)
	println(x)
}
