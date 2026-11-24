$test {
	backends: c, jit // too slow for the VM
}

$import crypto.pbkdf2
$import crypto.sha256
$import encoding.hex

fn pbkdf2_hex(password string, salt string, rounds int, len int) string {
	out := []u8{len: len}
	password_bytes := password.bytes()
	salt_bytes := salt.bytes()
	pbkdf2.key(sha256.make_hasher(), password_bytes, salt_bytes, rounds, &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	password_bytes.free()
	salt_bytes.free()
	return res
}

fn million_a_hex(h sha256.Hasher) string {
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
	assert million_a_hex(sha256.make_hasher()) == 'cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0'
	assert million_a_hex(sha256.make_hasher224()) == '20794655980c91d8bbb4c1ea97618a4bf03f42581948b2ee4ee7ad67'
}

fn test_pbkdf2_hmac_sha256_4096_rounds() {
	assert pbkdf2_hex('password', 'salt', 4096, 32) == 'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a'
	assert pbkdf2_hex('passwordPASSWORDpassword', 'saltSALTsaltSALTsaltSALTsaltSALTsalt', 4096, 40) == '348c89dbcbd32b2f32d814b8116e84cf2b17347ebc1800181c4e2a1fb8dd53e1c635518c7dac47e9'
}
