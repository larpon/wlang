fn push(out &[]int) {
	out << 1
}

fn relay(values []int) {
	push(&values)
}

fn main() {
	relay([1])
}
