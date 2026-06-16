fn maybe(present bool) ?int {
	if present {
		return 42
	}
	return none
}

fn main() {
	hit := 0
	if x := maybe(true) {
		assert x == 42
		hit = hit + 1
	} else {
		assert false
	}
	if _ := maybe(false) {
		assert false
	} else {
		hit = hit + 10
	}
	assert hit == 11
}
