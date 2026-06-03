fn used_indirect() int {
	return 1
}

fn used() int {
	return used_indirect()
}

fn dead() int {
	return 99
}

fn main() {
	used()
}
