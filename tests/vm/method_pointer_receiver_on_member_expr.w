struct Buf {
	n int
}

fn (b &Buf) bump() {
	b.n = b.n + 1
}

struct Holder {
	b Buf
}

fn main() {
	h := Holder{b: Buf{n: 5}}
	h.b.bump()
	assert h.b.n == 6
}
