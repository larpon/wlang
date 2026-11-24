$test {
	backends: c, jit // too slow for the VM
}

$import crypto.pbkdf2
$import crypto.sha1
$import encoding.hex

fn pbkdf2_hex(password string, salt string, rounds int, len int) string {
	out := []u8{len: len}
	password_bytes := password.bytes()
	salt_bytes := salt.bytes()
	pbkdf2.key(sha1.make_hasher(), password_bytes, salt_bytes, rounds, &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	password_bytes.free()
	salt_bytes.free()
	return res
}

fn test_million_a() {
	h := sha1.make_hasher()
	for _ in 0..1000000 {
		h.write_byte(u8(`a`))
	}
	got := []u8{len: sha1.size}
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == '34aa973cd4c4daa4f61eeb2bdbad27316534016f'
	got.free()
}

fn test_pbkdf2_hmac_sha1_rfc6070_4096_rounds() {
	assert pbkdf2_hex('password', 'salt', 4096, 20) == '4b007901b765489abead49d926f721d065a429c1'
	assert pbkdf2_hex('passwordPASSWORDpassword', 'saltSALTsaltSALTsaltSALTsaltSALTsalt', 4096, 25) == '3d2eec4fe41c849b80c8d83662c0e44a8b291a964cf2f07038'
	assert pbkdf2_hex('pass\x00word', 'sa\x00lt', 4096, 16) == '56fa6aa75548099dcc37d7f03425e0c3'
}
