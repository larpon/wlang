fn main() {
	x :: 1
	f := fn [&x]() int {
		return x
	}
	println(f())
}
