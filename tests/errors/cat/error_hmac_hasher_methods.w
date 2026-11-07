$import crypto.hmac

struct NotAHasher {
	state int
}

fn (h &NotAHasher) write(data []u8) {}

fn main() {
	out := []u8{len: 32}
	hmac.hmac(NotAHasher{}, [u8(1)], [u8(2)], out)
}
