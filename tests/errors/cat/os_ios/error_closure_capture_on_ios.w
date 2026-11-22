fn main() {
	count := 5
	add_count := fn [count](n int) int {
		return n + count
	}
	println(add_count(1))
}
