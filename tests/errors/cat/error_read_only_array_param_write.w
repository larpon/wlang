fn add(values []int) {
	values << 1
}

fn main() {
	a := []int{}
	add(&a)
}
