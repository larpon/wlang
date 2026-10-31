fn fixed_len.<$N int>(a [N]int) int {
	return N
}

fn main() {
	println(fixed_len.<int>([3]int{}))
}
