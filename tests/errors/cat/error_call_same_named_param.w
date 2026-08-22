fn count(count int) int {
	if count > 1 {
		return count(count - 1)
	}
	return count
}

fn main() {
	println(count(3))
}
