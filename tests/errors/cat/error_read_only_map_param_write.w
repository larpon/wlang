fn set(counts #[string]int) {
	counts['a'] = 1
}

fn main() {
	m := #[string]int{}
	set(&m)
}
