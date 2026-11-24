$test {
	backends: c, jit // too slow for the VM
}

$import crypto.sha512
$import encoding.hex

fn million_a_hex(h sha512.Hasher) string {
	for _ in 0..1000000 {
		h.write_byte(u8(`a`))
	}
	got := []u8{len: h.size()}
	h.sum(&got) or { panic(err.msg()) }
	res :: hex.encode(got)
	got.free()
	return res
}

fn test_million_a() {
	assert million_a_hex(sha512.make_hasher()) == 'e718483d0ce769644e2e42c7bc15b4638e1f98b13b2044285632a803afa973ebde0ff244877ea60a4cb0432ce577c31beb009c5c2c49aa2e4eadb217ad8cc09b'
	assert million_a_hex(sha512.make_hasher384()) == '9d0e1809716474cb086e834e310a4a1ced149e9c00f248527972cec5704c2a5b07b8b3dc38ecc4ebae97ddd87f3d8985'
}
