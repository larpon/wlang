pi :: f32(3.14159265)

fn take_index(i int) int {
	xs := []int{}
	xs << 10
	xs << 20
	return xs[i]
}

fn main() {
	println(take_index(1).str())
	println(take_index(pi).str())
}
