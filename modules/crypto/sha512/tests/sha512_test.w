$import crypto.hmac
$import crypto.pbkdf2
$import crypto.sha512
$import encoding.hex

c_message_448 :: 'abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq' // FIPS 180-4 SHA-256 two block message
c_message_896 :: 'abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu' // FIPS 180-4 SHA-512 two block message
c_rfc4231_long_data :: 'This is a test using a larger than block-size key and a larger than block-size data. The key needs to be hashed before being used by the HMAC algorithm.' // RFC 4231 test case 7 data

fn sha512_hex(s string) string {
	out := sha512.sum(s.bytes())
	res :: hex.encode(out)
	out.free()
	return res
}

fn sha384_hex(s string) string {
	out := sha512.sum384(s.bytes())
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

fn hmac_hex(h sha512.Hasher, key &[]u8, msg &[]u8) string {
	out := []u8{len: h.size()}
	hmac.hmac(h, key, msg, &out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	key.free()
	msg.free()
	return res
}

fn test_sha512_nist_vectors() {
	assert sha512_hex('') == 'cf83e1357eefb8bdf1542850d66d8007d620e4050b5715dc83f4a921d36ce9ce47d0d13c5d85f2b0ff8318d2877eec2f63b931bd47417a81a538327af927da3e'
	assert sha512_hex('abc') == 'ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f'
	assert sha512_hex(c_message_448) == '204a8fc6dda82f0a0ced7beb8e08a41657c16ef468b228a8279be331a703c33596fd15c13b1b07f9aa1d3bea57789ca031ad85c7a71dd70354ec631238ca3445'
	assert sha512_hex(c_message_896) == '8e959b75dae313da8cf4f72814fc143f8f7779c6eb9f7fa17299aeadb6889018501d289e4900f7e4331b99dec4b5433ac7d329eeb6dd26545e96e55b874be909'
}

fn test_sha384_nist_vectors() {
	assert sha384_hex('') == '38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b'
	assert sha384_hex('abc') == 'cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7'
	assert sha384_hex(c_message_448) == '3391fdddfc8dc7393707a65b1b4709397cf8b1d162af05abfe8f450de5f36bc6b0455a8520bc4e6f5fe95b1fe3c8452b'
	assert sha384_hex(c_message_896) == '09330c33f71147e83d192fc782cd1b4753111b173b3b05d22fa08086e3b0f712fcc7c71a557e2db966c3e9fa91746039'
}

fn test_split_writes_match_one_write() {
	data := []u8{len: 1000}
	for i in 0..data.len {
		data[i] = u8(i * 7 + 3)
	}
	for n in [0, 1, 111, 112, 127, 128, 129, 255, 256, 257, 999, 1000] {
		part := data.slice_view(0, n)
		want := sha512.sum(part)
		h := sha512.make_hasher()
		h.write(part.slice_view(0, n / 3))
		h.write(part.slice_view(n / 3, n))
		got := []u8{len: sha512.size}
		h.sum(&got) or { panic(err.msg()) }
		assert hex.encode(got) == hex.encode(want)
		got.free()
		want.free()
	}
	data.free()
}

fn test_digest_does_not_change_hasher() {
	h := sha512.make_hasher384()
	assert h.size() == sha512.size_384
	h.write('ab'.bytes())
	first :: h.digest()
	second :: h.digest()
	assert first == second
	h.write_byte(u8(`c`))
	got := []u8{len: sha512.size_384}
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == 'cb00753f45a35e8bb5a03d699ac65007272c32ab0eded1631a8b605a43ff5bed8086072ba1e7cc2358baeca134c825a7'
	h.reset()
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == '38b060a751ac96384cd9327eb1b1e36a21fdb71114be07434c0cc7bf63f6e1da274edebfe76f65fbd51ad2f14898b95b'
	got.free()
}

fn test_hmac_sha512_rfc4231() {
	h := sha512.make_hasher()
	assert hmac_hex(h, filled(0x0b, 20), 'Hi There'.bytes()) == '87aa7cdea5ef619d4ff0b4241a1d6cb02379f4e2ce4ec2787ad0b30545e17cdedaa833b7d6b8a702038b274eaea3f4e4be9d914eeb61f1702e696c203a126854'
	assert hmac_hex(h, 'Jefe'.bytes(), 'what do ya want for nothing?'.bytes()) == '164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea2505549758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737'
	assert hmac_hex(h, filled(0xaa, 20), filled(0xdd, 50)) == 'fa73b0089d56a284efb0f0756c890be9b1b5dbdd8ee81a3655f83e33b2279d39bf3e848279a722c806b485a47e67c807b946a337bee8942674278859e13292fb'
	assert hmac_hex(h, counting(25), filled(0xcd, 50)) == 'b0ba465637458c6990e5a8c5f61d4af7e576d97ff94b872de76f8050361ee3dba91ca5c11aa25eb4d679275cc5788063a5f19741120c4f2de2adebeb10a298dd'
	assert hmac_hex(h, filled(0xaa, 131), 'Test Using Larger Than Block-Size Key - Hash Key First'.bytes()) == '80b24263c7c1a3ebb71493c1dd7be8b49b46d1f41b4aeec1121b013783f8f3526b56d037e05f2598bd0fd2215d6a1e5295e64f73f63f0aec8b915a985d786598'
	assert hmac_hex(h, filled(0xaa, 131), c_rfc4231_long_data.bytes()) == 'e37b6a775dc87dbaa4dfa9f96e5e3ffddebd71f8867289865df5a32d20cdc944b6022cac3c4982b10d5eeb55c3e4de15134676fb6de0446065c97440fa8c6a58'
}

fn test_hmac_sha384_rfc4231() {
	h := sha512.make_hasher384()
	assert hmac_hex(h, filled(0x0b, 20), 'Hi There'.bytes()) == 'afd03944d84895626b0825f4ab46907f15f9dadbe4101ec682aa034c7cebc59cfaea9ea9076ede7f4af152e8b2fa9cb6'
	assert hmac_hex(h, 'Jefe'.bytes(), 'what do ya want for nothing?'.bytes()) == 'af45d2e376484031617f78d2b58a6b1b9c7ef464f5a01b47e42ec3736322445e8e2240ca5e69e2c78b3239ecfab21649'
	assert hmac_hex(h, filled(0xaa, 20), filled(0xdd, 50)) == '88062608d3e6ad8a0aa2ace014c8a86f0aa635d947ac9febe83ef4e55966144b2a5ab39dc13814b94e3ab6e101a34f27'
	assert hmac_hex(h, counting(25), filled(0xcd, 50)) == '3e8a69b7783c25851933ab6290af6ca77a9981480850009cc5577c6e1f573b4e6801dd23c4a7d679ccf8a386c674cffb'
	assert hmac_hex(h, filled(0xaa, 131), 'Test Using Larger Than Block-Size Key - Hash Key First'.bytes()) == '4ece084485813e9088d2c63a041bc5b44f9ef1012a2b588f3cd11f05033ac4c60c2ef6ab4030fe8296248df163f44952'
	assert hmac_hex(h, filled(0xaa, 131), c_rfc4231_long_data.bytes()) == '6617178e941f020d351e2f254e8fd32c602420feb0b8fb9adccebb82461e99c5a678cc31e799176d3860e6110c46523e'
}

fn test_pbkdf2_hmac_sha512() {
	out := []u8{len: 64}
	password := 'password'.bytes()
	salt := 'salt'.bytes()
	pbkdf2.key(sha512.make_hasher(), password, salt, 1, &out) or { panic(err.msg()) }
	assert hex.encode(out) == '867f70cf1ade02cff3752599a3a53dc4af34c7a669815ae5d513554e1c8cf252c02d470a285a0501bad999bfe943c08f050235d7d68b1da55e63f73b60a57fce'
	out.free()
	password.free()
	salt.free()
}

fn test_sum_output_too_short() {
	h := sha512.make_hasher()
	out := []u8{len: 15}
	h.sum(&out) or {
		assert err.msg() == 'sha512: digest output must be at least ${sha512.make_hasher().size()} bytes, got 15'
		out.free()
		return
	}
	assert false
}
