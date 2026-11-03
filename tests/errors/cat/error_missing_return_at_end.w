fn sign(a int) int {
	if a > 0 {
		return 1
	} else if a < 0 {
		return -1
	}
}

fn main() {
	println(sign(0))
}
