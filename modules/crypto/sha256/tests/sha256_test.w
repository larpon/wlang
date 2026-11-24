$import crypto.hmac
$import crypto.pbkdf2
$import crypto.sha256
$import encoding.hex

c_message_448 :: 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq' // FIPS 180-4 two block message
c_message_896 :: 'abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu' // FIPS 180-4 SHA-512 two block message
c_rfc4231_long_data :: 'This is a test using a larger than block-size key and a larger than block-size data. The key needs to be hashed before being used by the HMAC algorithm.' // RFC 4231 test case 7 data

fn sha256_hex(s string) string {
	out := sha256.sum(s.bytes())
	res :: hex.encode(out)
	out.free()
	return res
}

fn sha224_hex(s string) string {
	out := sha256.sum224(s.bytes())
	res :: hex.encode(out)
	out.free()
	return res
}

fn filled(value u8, n int) []u8 {
	data := []u8{len: n}
	for i in 0..n {
		data[i] = value
	}
	return data
}

fn counting(n int) []u8 {
	data := []u8{len: n}
	for i in 0..n {
		data[i] = u8(i + 1)
	}
	return data
}

fn hmac_hex(h sha256.Hasher, key &[]u8, msg &[]u8) string {
	out := []u8{len: h.size()}
	hmac.hmac(h, key, msg, &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	key.free()
	msg.free()
	return res
}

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

fn test_sha256_nist_vectors() {
	assert sha256_hex('') == 'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855'
	assert sha256_hex('abc') == 'ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad'
	assert sha256_hex(c_message_448) == '248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1'
	assert sha256_hex(c_message_896) == 'cf5b16a778af8380036ce59e7b0492370b249b11e8f07a51afac45037afee9d1'
}

fn test_sha224_nist_vectors() {
	assert sha224_hex('') == 'd14a028c2a3a2bc9476102bb288234c415a2b01f828ea62ac5b3e42f'
	assert sha224_hex('abc') == '23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7'
	assert sha224_hex(c_message_448) == '75388b16512776cc5dba5da1fd890150b0c6455cb4f58b1952522525'
	assert sha224_hex(c_message_896) == 'c97ca9a559850ce97a04a96def6d99a9e0e0e2ab14e6b8df265fc0b3'
}

fn test_split_writes_match_one_write() {
	data := []u8{len: 1000}
	for i in 0..data.len {
		data[i] = u8(i * 7 + 3)
	}
	for n in [0, 1, 55, 56, 63, 64, 65, 127, 128, 129, 999, 1000] {
		part := data.slice_view(0, n)
		want := sha256.sum(part)
		h := sha256.make_hasher()
		h.write(part.slice_view(0, n / 3))
		h.write(part.slice_view(n / 3, n))
		got := []u8{len: sha256.size}
		h.sum(&got) or { panic(err.msg()) }
		assert hex.encode(got) == hex.encode(want)
		got.free()
		want.free()
	}
	data.free()
}

fn test_digest_does_not_change_hasher() {
	h := sha256.make_hasher224()
	assert h.size() == sha256.size_224
	h.write('ab'.bytes())
	first :: h.digest()
	second :: h.digest()
	assert first == second
	h.write_byte(u8(`c`))
	got := []u8{len: sha256.size_224}
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == '23097d223405d8228642a477bda255b32aadbce4bda0b3f7e36c9da7'
	h.reset()
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == 'd14a028c2a3a2bc9476102bb288234c415a2b01f828ea62ac5b3e42f'
	got.free()
}

fn test_hmac_sha256_rfc4231() {
	h := sha256.make_hasher()
	assert hmac_hex(h, filled(0x0b, 20), 'Hi There'.bytes()) == 'b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7'
	assert hmac_hex(h, 'Jefe'.bytes(), 'what do ya want for nothing?'.bytes()) == '5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843'
	assert hmac_hex(h, filled(0xaa, 20), filled(0xdd, 50)) == '773ea91e36800e46854db8ebd09181a72959098b3ef8c122d9635514ced565fe'
	assert hmac_hex(h, counting(25), filled(0xcd, 50)) == '82558a389a443c0ea4cc819899f2083a85f0faa3e578f8077a2e3ff46729665b'
	assert hmac_hex(h, filled(0xaa, 131), 'Test Using Larger Than Block-Size Key - Hash Key First'.bytes()) == '60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54'
	assert hmac_hex(h, filled(0xaa, 131), c_rfc4231_long_data.bytes()) == '9b09ffa71b942fcb27635fbcd5b0e944bfdc63644f0713938a7f51535c3a35e2'
}

fn test_hmac_sha224_rfc4231() {
	h := sha256.make_hasher224()
	assert hmac_hex(h, filled(0x0b, 20), 'Hi There'.bytes()) == '896fb1128abbdf196832107cd49df33f47b4b1169912ba4f53684b22'
	assert hmac_hex(h, 'Jefe'.bytes(), 'what do ya want for nothing?'.bytes()) == 'a30e01098bc6dbbf45690f3a7e9e6d0f8bbea2a39e6148008fd05e44'
	assert hmac_hex(h, filled(0xaa, 20), filled(0xdd, 50)) == '7fb3cb3588c6c1f6ffa9694d7d6ad2649365b0c1f65d69d1ec8333ea'
	assert hmac_hex(h, counting(25), filled(0xcd, 50)) == '6c11506874013cac6a2abc1bb382627cec6a90d86efc012de7afec5a'
	assert hmac_hex(h, filled(0xaa, 131), 'Test Using Larger Than Block-Size Key - Hash Key First'.bytes()) == '95e9a0db962095adaebe9b2d6f0dbce2d499f112f2d2b7273fa6870e'
	assert hmac_hex(h, filled(0xaa, 131), c_rfc4231_long_data.bytes()) == '3a854166ac5d9f023f54d517d0b39dbd946770db9c2b95c9f6f565d1'
}

fn test_pbkdf2_hmac_sha256() {
	assert pbkdf2_hex('password', 'salt', 1, 32) == '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b'
	assert pbkdf2_hex('password', 'salt', 2, 32) == 'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43'
}

fn test_sum_output_too_short() {
	h := sha256.make_hasher()
	out := []u8{len: 15}
	h.sum(&out) or {
		assert err.msg() == 'sha256: digest output must be at least ${sha256.make_hasher().size()} bytes, got 15'
		out.free()
		return
	}
	assert false
}
