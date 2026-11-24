$import crypto.pbkdf2
$import crypto.sha3
$import encoding.hex

fn pbkdf2_hex(password []u8, salt string, rounds int, len int) string {
	out := []u8{len: len}
	pbkdf2.key(sha3.make_hasher256(), password, salt.bytes(), rounds, &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	return res
}

fn test_pbkdf2_known_answers() {
	password := 'password'.bytes()
	key1 :: pbkdf2_hex(password, 'salt', 1, 32)
	assert key1 == '94613f3ee2ea730e0b06754f3fc816d4f87c9be9cbd8556b5d59b52330e333a8'
	key2 :: pbkdf2_hex(password, 'salt', 2, 32)
	assert key2 == '4c915baedd1773383e77fcfe38114ca7514010adec24b47290ec170208423f76'

	key64 :: pbkdf2_hex(password, 'salt', 100, 64)
	assert key64.substr(0, 64) == '3662b9455cde6979b1d5d866df806e1fe15954073e07c7c2acf2c80205074e46'
	assert key64.substr(64, 128) == 'd2226ae0253297f80a7dc846471882a3d88e0d7349805f3e866b35fd8e410957'
	key40 :: pbkdf2_hex(password, 'salt', 100, 40)
	assert key40 == '3662b9455cde6979b1d5d866df806e1fe15954073e07c7c2acf2c80205074e46d2226ae0253297f8'

	long_password := []u8{len: 200}
	for i in 0..long_password.len {
		long_password[i] = u8(i)
	}
	long_key :: pbkdf2_hex(long_password, 'NaCl', 2, 40)
	assert long_key == 'd5683cd722d3dcc87ce42fc7ae108300cb46bddd13550d1782306dc4ac60612404ce59026b8fa89e'
	long_password.free()
	password.free()
}

fn test_pbkdf2_rejects_zero_rounds() {
	out := []u8{len: 32}
	pbkdf2.key(sha3.make_hasher256(), 'password'.bytes(), 'salt'.bytes(), 0, &out) or {
		assert err.msg().contains('rounds')
		out.free()
		return
	}
	assert false
}
