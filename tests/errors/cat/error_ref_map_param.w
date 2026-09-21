fn count(m &#[string]int) int {
	return m.len
}

fn main() {
	m := #[string]int{}
	m['a'] = 1
	println(count(&m))
}
