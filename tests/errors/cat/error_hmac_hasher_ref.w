$import crypto.hmac
$import crypto.sha3

fn main() {
	h := sha3.make_hasher256()
	out := []u8{len: 32}
	hmac.hmac(&h, [u8(1)], [u8(2)], out)
}
