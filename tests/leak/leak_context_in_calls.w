fn read_ctx() int {
	return context.user_index
}

fn main() {
	acc := 0
	n := 0
	for n < @d.iters {
		acc = acc + read_ctx()
		n = n + 1
	}
	println(acc)
}
