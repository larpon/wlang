struct ValueBuf.<$N int, $T> {
	data [N]T
	len  int
}

fn main() {
	x := ValueBuf.<int, int>{len: 1}
	println(x.data.len)
}
