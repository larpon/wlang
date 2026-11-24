$import crypto.hmac
$import crypto.pbkdf2
$import crypto.sha1
$import encoding.hex

fn sha1_hex(s string) string {
	out := sha1.sum(s.bytes())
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

fn hmac_hex(key &[]u8, msg &[]u8) string {
	out := []u8{len: sha1.size}
	hmac.hmac(sha1.make_hasher(), key, msg, &out) or { panic(err.msg()) }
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
	pbkdf2.key(sha1.make_hasher(), password_bytes, salt_bytes, rounds, &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	password_bytes.free()
	salt_bytes.free()
	return res
}

fn test_fips_vectors() {
	assert sha1_hex('') == 'da39a3ee5e6b4b0d3255bfef95601890afd80709'
	assert sha1_hex('abc') == 'a9993e364706816aba3e25717850c26c9cd0d89d'
	assert sha1_hex('abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq') == '84983e441c3bd26ebaae4aa1f95129e5e54670f1'
	assert sha1_hex('abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu') == 'a49b2446a02c645bf419f995b67091253a04a259'
	// RFC 3174 test 4
	assert sha1_hex('0123456701234567012345670123456701234567012345670123456701234567'.repeat(10)) == 'dea356a2cddd90c7a7ecedc5ebb563934f460452'
}

fn test_split_writes_match_one_write() {
	data := []u8{len: 1000}
	for i in 0..data.len {
		data[i] = u8(i * 7 + 3)
	}
	for n in [0, 1, 55, 56, 63, 64, 65, 127, 128, 129, 999, 1000] {
		part := data.slice_view(0, n)
		want := sha1.sum(part)
		h := sha1.make_hasher()
		h.write(part.slice_view(0, n / 3))
		h.write(part.slice_view(n / 3, n))
		got := []u8{len: sha1.size}
		h.sum(&got) or { panic(err.msg()) }
		assert hex.encode(got) == hex.encode(want)
		got.free()
		want.free()
	}
	data.free()
}

fn test_digest_does_not_change_hasher() {
	h := sha1.make_hasher()
	h.write('ab'.bytes())
	first :: h.digest()
	second :: h.digest()
	assert first == second
	h.write_byte(u8(`c`))
	got := []u8{len: sha1.size}
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == 'a9993e364706816aba3e25717850c26c9cd0d89d'
	h.reset()
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == 'da39a3ee5e6b4b0d3255bfef95601890afd80709'
	got.free()
}

fn test_hmac_sha1_rfc2202() {
	assert hmac_hex(filled(0x0b, 20), 'Hi There'.bytes()) == 'b617318655057264e28bc0b6fb378c8ef146be00'
	assert hmac_hex('Jefe'.bytes(), 'what do ya want for nothing?'.bytes()) == 'effcdf6ae5eb2fa2d27416d5f184df9c259a7c79'
	assert hmac_hex(filled(0xaa, 20), filled(0xdd, 50)) == '125d7342b9ac11cd91a39af48aa17b4f63f175d3'
	key4 := []u8{len: 25}
	for i in 0..key4.len {
		key4[i] = u8(i + 1)
	}
	assert hmac_hex(&key4, filled(0xcd, 50)) == '4c9007f4026250c6bc8414f9bf50c86c2d7235da'
	assert hmac_hex(filled(0xaa, 80), 'Test Using Larger Than Block-Size Key - Hash Key First'.bytes()) == 'aa4ae5e15272d00e95705637ce8a3b55ed402112'
	assert hmac_hex(filled(0xaa, 80), 'Test Using Larger Than Block-Size Key and Larger Than One Block-Size Data'.bytes()) == 'e8e99d0f45237d786d6bbaa7965c7808bbff1a91'
}

fn test_pbkdf2_hmac_sha1_rfc6070() {
	assert pbkdf2_hex('password', 'salt', 1, 20) == '0c60c80f961f0e71f3a9b524af6012062fe037a6'
	assert pbkdf2_hex('password', 'salt', 2, 20) == 'ea6c014dc72d6f8ccd1ed92ace1d41f0d8de8957'
}

fn test_sum_output_too_short() {
	h := sha1.make_hasher()
	out := []u8{len: 15}
	h.sum(&out) or {
		assert err.msg() == 'sha1: digest output must be at least ${sha1.make_hasher().size()} bytes, got 15'
		out.free()
		return
	}
	assert false
}
