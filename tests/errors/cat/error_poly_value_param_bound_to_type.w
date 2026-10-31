struct ValueBuf.<$N int, $T> {
	data [N]T
	len  int
}

fn first(b ValueBuf.<$N, $T>, x $N) int {
	return b.len
}

fn main() {
	x := ValueBuf.<3, int>{len: 1}
	println(first(x, 2))
}
