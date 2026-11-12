fn main() {
	x := 1
	f := fn [x]() int {
		g := fn [&x]() {
			x += 1
		}
		g()
		return x
	}
	println(f())
}
