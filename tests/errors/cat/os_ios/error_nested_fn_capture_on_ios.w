fn main() {
	count := 5
	fn [count] add_count(n int) int {
		return n + count
	}
	println(add_count(1))
}
