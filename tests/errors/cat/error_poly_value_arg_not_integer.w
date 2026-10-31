struct ValueBuf.<$N int, $T> {
	data [N]T
	len  int
}

name :: 'a'

fn main() {
	x := ValueBuf.<name, int>{len: 1}
	println(x.len)
}
