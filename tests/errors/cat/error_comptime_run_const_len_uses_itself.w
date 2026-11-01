fn sizes() [c_size]int {
	return [c_size]int{}
}

fn size() int {
	return sizes().len
}

c_size :: $run size()

fn main() {
	println(c_size)
}
