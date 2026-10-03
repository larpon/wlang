struct Buf {
	n int
}

fn (b &Buf) bump() {
	b.n = b.n + 1
}

struct BufOwner {
	b Buf
}

fn test_method_pointer_receiver_on_member_expr() {
	h := BufOwner{b: Buf{n: 5}}
	h.b.bump()
	assert h.b.n == 6
}
