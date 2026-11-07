$import crypto.rand
$import crypto.hmac

fn test_read() {
	a := []u8{len: 300}
	b := []u8{len: 300}
	rand.read(a) or { panic(err.msg()) }
	rand.read(b) or { panic(err.msg()) }
	assert !hmac.equal(a, b)
	a.free()
	b.free()
}
