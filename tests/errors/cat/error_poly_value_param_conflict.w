struct ValueBuf.<$N int, $T> {
	data [N]T
	len  int
}

fn buf_lens(a ValueBuf.<$N, $T>, b ValueBuf.<$N, $T>) int {
	return N + a.len + b.len
}

fn main() {
	x := ValueBuf.<3, int>{len: 1}
	z := ValueBuf.<4, int>{len: 2}
	println(buf_lens(x, z))
}
