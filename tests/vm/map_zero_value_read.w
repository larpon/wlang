struct Holder {
	m #[string]int
}

fn main() {
	h := Holder{}
	assert h.m['x'] == 0
	assert !('x' in h.m)
	assert h.m.len == 0
}
