$import crypto.hmac
$import crypto.sha3
$import encoding.hex

fn key_bytes(n int) []u8 {
	key := []u8{len: n}
	for i in 0..n {
		key[i] = u8(i)
	}
	return key
}

fn hmac_hex(key []u8, msg string) string {
	out := []u8{len: sha3.size_256}
	hmac.hmac(sha3.make_hasher256(), key, msg.bytes(), &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	return res
}

fn test_hmac_known_answers() {
	key32 := key_bytes(32)
	mac32 :: hmac_hex(key32, 'Sample message for keylen<blocklen')
	assert mac32 == '4fe8e202c4f058e8dddc23d8c34e467343e23555e24fc2f025d598f558f67205'
	key136 := key_bytes(136)
	mac136 :: hmac_hex(key136, 'Sample message for keylen=blocklen')
	assert mac136 == '68b94e2e538a9be4103bebb5aa016d47961d4d1aa906061313b557f8af2c3faa'
	key168 := key_bytes(168)
	mac168 :: hmac_hex(key168, 'Sample message for keylen>blocklen')
	assert mac168 == '9bcf2c238e235c3ce88404e813bd2f3a97185ac6f238c63d6229a00b07974258'
	key32.free()
	key136.free()
	key168.free()
}

fn test_equal() {
	a := key_bytes(16)
	b := key_bytes(16)
	assert hmac.equal(a, b)
	b[15] = u8(0)
	assert !hmac.equal(a, b)
	assert !hmac.equal(a, b.slice_view(0, 8))
	a.free()
	b.free()
}

fn test_hmac_output_too_short() {
	out := []u8{len: 31}
	hmac.hmac(sha3.make_hasher256(), 'key'.bytes(), 'msg'.bytes(), &out) or {
		assert err.msg() == 'hmac: output must be at least 32 bytes, got 31'
		out.free()
		return
	}
	assert false
}
