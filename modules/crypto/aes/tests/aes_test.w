$import crypto.aes
$import encoding.hex
$import mem.leak

c_sp800_38a_plain :: '6bc1bee22e409f96e93d7e117393172aae2d8a571e03ac9c9eb76fac45af8e5130c81c46a35ce411e5fbc1191a0a52eff69f2445df4f9b17ad2b417be66c3710' // NIST SP 800-38A F.2 plaintext
c_sp800_38a_iv :: '000102030405060708090a0b0c0d0e0f' // NIST SP 800-38A F.2 IV
c_key128 :: '2b7e151628aed2a6abf7158809cf4f3c' // NIST SP 800-38A F.2.1 key
c_key192 :: '8e73b0f7da0e6452c810f32b809079e562f8ead2522c6b7b' // NIST SP 800-38A F.2.3 key
c_key256 :: '603deb1015ca71be2b73aef0857d77811f352c073b6108d72d9810a30914dff4' // NIST SP 800-38A F.2.5 key

fn encrypt_block_hex(key_hex string, plain_hex string) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	block := hex.decode(plain_hex) or { panic(err.msg()) }
	c :: aes.make_cipher(key) or { panic(err.msg()) }
	c.encrypt_block(block, &block) or { panic(err.msg()) }
	res :: hex.encode(block)
	c.decrypt_block(block, &block) or { panic(err.msg()) }
	assert hex.encode(block) == plain_hex
	key.free()
	block.free()
	return res
}

fn cbc_blocks_hex(key_hex string, iv_hex string, plain_hex string) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	data := hex.decode(plain_hex) or { panic(err.msg()) }
	prev := hex.decode(iv_hex) or { panic(err.msg()) }
	c :: aes.make_cipher(key) or { panic(err.msg()) }
	for start := 0; start < data.len; start += aes.block_size {
		block := data.slice_view(start, start + aes.block_size)
		for i in 0..aes.block_size {
			block[i] ^= prev[i]
		}
		c.encrypt_block(block, &block) or { panic(err.msg()) }
		for i in 0..aes.block_size {
			prev[i] = block[i]
		}
	}
	res :: hex.encode(data)
	key.free()
	data.free()
	prev.free()
	return res
}

fn cbc_encrypt_hex(key_hex string, iv_hex string, plain []u8) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	iv := hex.decode(iv_hex) or { panic(err.msg()) }
	out := aes.cbc_encrypt(key, iv, plain) or { panic(err.msg()) }
	res :: hex.encode(out)
	back := aes.cbc_decrypt(key, iv, out) or { panic(err.msg()) }
	assert back == plain
	key.free()
	iv.free()
	out.free()
	back.free()
	return res
}

fn cbc_decrypt_error(key_hex string, data_hex string) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	iv := hex.decode(c_sp800_38a_iv) or { panic(err.msg()) }
	data := hex.decode(data_hex) or { panic(err.msg()) }
	plain := aes.cbc_decrypt(key, iv, data) or {
		key.free()
		iv.free()
		data.free()
		return err.msg()
	}
	plain.free()
	key.free()
	iv.free()
	data.free()
	return ''
}

fn test_fips197_appendix_c() {
	plain :: '00112233445566778899aabbccddeeff'
	assert encrypt_block_hex('000102030405060708090a0b0c0d0e0f', plain) == '69c4e0d86a7b0430d8cdb78070b4c55a'
	assert encrypt_block_hex('000102030405060708090a0b0c0d0e0f1011121314151617', plain) == 'dda97ca4864cdfe06eaf70a0ec0d7191'
	assert encrypt_block_hex('000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f', plain) == '8ea2b7ca516745bfeafc49904b496089'
}

fn test_sp800_38a_cbc_blocks() {
	assert cbc_blocks_hex(c_key128, c_sp800_38a_iv, c_sp800_38a_plain) == '7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b273bed6b8e3c1743b7116e69e222295163ff1caa1681fac09120eca307586e1a7'
	assert cbc_blocks_hex(c_key192, c_sp800_38a_iv, c_sp800_38a_plain) == '4f021db243bc633d7178183a9fa071e8b4d9ada9ad7dedf4e5e738763f69145a571b242012fb7ae07fa9baac3df102e008b0e27988598881d920a9e64f5615cd'
	assert cbc_blocks_hex(c_key256, c_sp800_38a_iv, c_sp800_38a_plain) == 'f58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d39f23369a9d9bacfa530e26304231461b2eb05e2c39be9fcda6c19078c6a9d1b'
}

fn test_cbc_with_padding() {
	// expected values from `openssl enc -aes-<bits>-cbc -K <key> -iv <iv>`
	plain := hex.decode(c_sp800_38a_plain) or { panic(err.msg()) }
	assert cbc_encrypt_hex(c_key128, c_sp800_38a_iv, plain) == '7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b273bed6b8e3c1743b7116e69e222295163ff1caa1681fac09120eca307586e1a78cb82807230e1321d3fae00d18cc2012'
	assert cbc_encrypt_hex(c_key256, c_sp800_38a_iv, plain) == 'f58c4c04d6e5f1ba779eabfb5f7bfbd69cfc4e967edb808d679f777bc6702c7d39f23369a9d9bacfa530e26304231461b2eb05e2c39be9fcda6c19078c6a9d1b3f461796d6b0d6b2e0c2a72b4d80e644'
	plain.free()
	assert cbc_encrypt_hex('000102030405060708090a0b0c0d0e0f1011121314151617', 'f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff', 'The quick brown fox jumps over the lazy dog'.bytes()) == '227a8bf0a95ed1de5f17d5ab73dd1345a54bfb499f80cc2eb3b17a041d9c58015c3a7313524b9e8ecd904e68b6d74aa8'
	assert cbc_encrypt_hex(c_key128, c_sp800_38a_iv, []u8{}) == 'c84af0b613435d5d9182801a9bd9320b'
}

fn test_cbc_decrypt_errors() {
	assert cbc_decrypt_error(c_key128, '') == 'aes: CBC data must be a positive multiple of 16 bytes, got 0'
	assert cbc_decrypt_error(c_key128, 'c84af0b613435d5d9182801a9bd932') == 'aes: CBC data must be a positive multiple of 16 bytes, got 15'

	assert cbc_decrypt_error(c_key128, '8cb82807230e1321d3fae00d18cc2012') == 'aes: wrong CBC padding'

	assert cbc_decrypt_error(c_key128, '7649abac8119b246cee98e9b12e9197d5086cb9b507219ee95db113a917678b273bed6b8e3c1743b7116e69e222295163ff1caa1681fac09120eca307586e1a7') == 'aes: wrong CBC padding'
}

fn test_key_length() {
	key := []u8{len: 15}
	aes.make_cipher(key) or {
		assert err.msg() == 'aes: key must be 16, 24 or 32 bytes, got 15'
		key.free()
		return
	}
	assert false
}

fn test_iv_length() {
	key := []u8{len: 16}
	iv := []u8{len: 8}
	out := aes.cbc_encrypt(key, iv, []u8{}) or {
		assert err.msg() == 'aes: IV must be 16 bytes, got 8'
		key.free()
		iv.free()
		return
	}
	out.free()
	assert false
}

fn test_cbc_decrypt_iv_and_key_length() {
	error_count := 0
	data := []u8{len: 16}
	short_iv := []u8{len: 15}
	iv := []u8{len: 16}
	short_key := []u8{len: 17}
	aes.cbc_decrypt(short_key, short_iv, data) or {
		assert err.msg() == 'aes: IV must be 16 bytes, got 15'
		error_count++
	}
	aes.cbc_decrypt(short_key, iv, data) or {
		assert err.msg() == 'aes: key must be 16, 24 or 32 bytes, got 17'
		error_count++
	}
	data.free()
	short_iv.free()
	iv.free()
	short_key.free()
	assert error_count == 2
}

fn cbc_decrypt_last_block(tail_hex string) string {
	tail := hex.decode(tail_hex) or { panic(err.msg()) }
	key := hex.decode(c_key128) or { panic(err.msg()) }
	iv := hex.decode(c_sp800_38a_iv) or { panic(err.msg()) }
	data := []u8{len: 32 - tail.len}
	for b in tail {
		data << b
	}
	c := aes.make_cipher(key) or { panic(err.msg()) }
	chain := iv.clone()
	c.cbc_encrypt_blocks(&chain, data, &data) or { panic(err.msg()) }
	res := ''
	plain := aes.cbc_decrypt(key, iv, data) or {
		res = err.msg()
		[]u8{}
	}
	if res == '' {
		res = 'ok ${plain.len}'
	}
	plain.free()
	chain.free()
	data.free()
	iv.free()
	key.free()
	tail.free()
	return res
}

fn test_cbc_padding() {
	assert cbc_decrypt_last_block('01') == 'ok 31'
	assert cbc_decrypt_last_block('0202') == 'ok 30'
	assert cbc_decrypt_last_block('10101010101010101010101010101010') == 'ok 16'
	assert cbc_decrypt_last_block('0f10101010101010101010101010101010') == 'ok 16'
	assert cbc_decrypt_last_block('00') == 'aes: wrong CBC padding'
	assert cbc_decrypt_last_block('11') == 'aes: wrong CBC padding'
	assert cbc_decrypt_last_block('ff') == 'aes: wrong CBC padding'
	assert cbc_decrypt_last_block('0102') == 'aes: wrong CBC padding'
	assert cbc_decrypt_last_block('0303') == 'aes: wrong CBC padding'
	assert cbc_decrypt_last_block('00000000000000000000000000000010') == 'aes: wrong CBC padding'
}

fn test_cbc_blocks_in_pieces() {
	key := hex.decode(c_key256) or { panic(err.msg()) }
	plain := hex.decode(c_sp800_38a_plain) or { panic(err.msg()) }
	c := aes.make_cipher(key) or { panic(err.msg()) }
	iv := hex.decode(c_sp800_38a_iv) or { panic(err.msg()) }
	data := []u8{len: plain.len}
	c.cbc_encrypt_blocks(&iv, plain.slice_view(0, 16), data.slice_view(0, 16)) or { panic(err.msg()) }
	c.cbc_encrypt_blocks(&iv, plain.slice_view(16, 64), data.slice_view(16, 64)) or { panic(err.msg()) }
	assert hex.encode(data) == cbc_blocks_hex(c_key256, c_sp800_38a_iv, c_sp800_38a_plain)
	assert hex.encode(iv) == 'b2eb05e2c39be9fcda6c19078c6a9d1b'
	// decrypt in place
	chain := hex.decode(c_sp800_38a_iv) or { panic(err.msg()) }
	c.cbc_decrypt_blocks(&chain, data.slice_view(0, 48), data.slice_view(0, 48)) or { panic(err.msg()) }
	c.cbc_decrypt_blocks(&chain, data.slice_view(48, 64), data.slice_view(48, 64)) or { panic(err.msg()) }
	assert data == plain
	assert chain == iv
	// `dst` other than `src`
	block := []u8{len: 16}
	c.encrypt_block(plain, &block) or { panic(err.msg()) }
	assert hex.encode(block) == 'f3eed1bdb5d2a03c064b5a7e3db181f8'
	c.clear()
	c.encrypt_block(plain, &block) or { panic(err.msg()) }
	assert hex.encode(block) != 'f3eed1bdb5d2a03c064b5a7e3db181f8'
	block.free()
	chain.free()
	data.free()
	iv.free()
	plain.free()
	key.free()
}

fn test_ctr() {
	error_count := 0
	key := hex.decode(c_key128) or { panic(err.msg()) }
	iv := hex.decode('f0f1f2f3f4f5f6f7f8f9fafbfcfdfeff') or { panic(err.msg()) }
	plain := hex.decode(c_sp800_38a_plain) or { panic(err.msg()) }
	data := []u8{len: plain.len}
	ctr := aes.make_ctr(key, iv) or { panic(err.msg()) }
	ctr.xor_key_stream(plain.slice_view(0, 5), data.slice_view(0, 5)) or { panic(err.msg()) }
	ctr.xor_key_stream(plain.slice_view(5, 64), data.slice_view(5, 64)) or { panic(err.msg()) }
	// NIST SP 800-38A F.5.1
	assert hex.encode(data) == '874d6191b620e3261bef6864990db6ce9806f66b7970fdff8617187bb9fffdff5ae4df3edbd5d35e5b4f09020db03eab1e031dda2fbe03d1792170a0f3009cee'
	back := aes.make_ctr(key, iv) or { panic(err.msg()) }
	back.xor_key_stream(data, &data) or { panic(err.msg()) }
	assert data == plain
	ctr.clear()
	back.clear()
	short_iv := []u8{len: 12}
	aes.make_ctr(key, short_iv) or {
		assert err.msg() == 'aes: IV must be 16 bytes, got 12'
		error_count++
	}
	short_iv.free()
	data.free()
	plain.free()
	iv.free()
	key.free()
	assert error_count == 1
}

fn test_gcm() {
	error_count := 0
	// test cases 2 and 4 of "The Galois/Counter Mode of Operation (GCM)" by McGrew and Viega
	zero_key := []u8{len: 16}
	zero_nonce := []u8{len: 12}
	zero_plain := []u8{len: 16}
	gcm := aes.make_gcm(zero_key) or { panic(err.msg()) }
	sealed := gcm.seal(zero_nonce, zero_plain, []u8{}) or { panic(err.msg()) }
	assert hex.encode(sealed) == '0388dace60b6a392f328c2b971b2fe78ab6e47d42cec13bdf53a67b21257bddf'
	sealed.free()
	key := hex.decode('feffe9928665731c6d6a8f9467308308') or { panic(err.msg()) }
	nonce := hex.decode('cafebabefacedbaddecaf888') or { panic(err.msg()) }
	plain := hex.decode('d9313225f88406e5a55909c5aff5269a86a7a9531534f7da2e4c303d8a318a721c3c0c95956809532fcf0e2449a6b525b16aedf5aa0de657ba637b39') or { panic(err.msg()) }
	additional := hex.decode('feedfacedeadbeeffeedfacedeadbeefabaddad2') or { panic(err.msg()) }
	gcm = aes.make_gcm(key) or { panic(err.msg()) }
	sealed = gcm.seal(nonce, plain, additional) or { panic(err.msg()) }
	assert hex.encode(sealed) == '42831ec2217774244b7221b784d0d49ce3aa212f2c02a4e035c17e2329aca12e21d514b25466931c7d8f6a5aac84aa051ba30b396a0aac973d58e0915bc94fbc3221a5db94fae95ae7121a47'
	opened := gcm.open(nonce, sealed, additional) or { panic(err.msg()) }
	assert opened == plain
	opened.free()

	for i in [0, sealed.len - 1] {
		sealed[i] ^= 1
		gcm.open(nonce, sealed, additional) or {
			assert err.msg() == 'aes: GCM authentication failed'
			error_count++
		}
		sealed[i] ^= 1
	}
	additional[0] ^= 1
	gcm.open(nonce, sealed, additional) or {
		assert err.msg() == 'aes: GCM authentication failed'
		error_count++
	}
	gcm.open(nonce, sealed.slice_view(0, 15), additional) or {
		assert err.msg() == 'aes: GCM data must be at least 16 bytes, got 15'
		error_count++
	}
	gcm.seal(nonce.slice_view(0, 8), plain, additional) or {
		assert err.msg() == 'aes: GCM nonce must be 12 bytes, got 8'
		error_count++
	}
	gcm.clear()
	sealed.free()
	additional.free()
	plain.free()
	nonce.free()
	key.free()
	zero_plain.free()
	zero_nonce.free()
	zero_key.free()
	assert error_count == 5
}

fn test_no_leaks() {
	error_count := 0
	la := leak.make_allocator()
	key := []u8{len: 32}
	iv := []u8{len: 16}
	nonce := []u8{len: 12}
	plain := 'The quick brown fox jumps over the lazy dog'.bytes()
	data := aes.cbc_encrypt(key, iv, plain, la.allocator()) or { panic(err.msg()) }
	back := aes.cbc_decrypt(key, iv, data, la.allocator()) or { panic(err.msg()) }
	assert back == plain
	data[data.len - 1] ^= 1
	aes.cbc_decrypt(key, iv, data, la.allocator()) or {
		assert err.msg() == 'aes: wrong CBC padding'
		error_count++
	}
	gcm := aes.make_gcm(key) or { panic(err.msg()) }
	sealed := gcm.seal(nonce, plain, []u8{}, la.allocator()) or { panic(err.msg()) }
	opened := gcm.open(nonce, sealed, []u8{}, la.allocator()) or { panic(err.msg()) }
	assert opened == plain
	for buf in [data, back, sealed, opened] {
		buf.free()
	}
	assert la.ok(), la.summary(context.temp_allocator)
	plain.free()
	nonce.free()
	iv.free()
	key.free()
	assert error_count == 1
}

fn test_argument_errors() {
	error_count := 0
	key := []u8{len: 16}
	c := aes.make_cipher(key) or { panic(err.msg()) }
	block := []u8{len: 16}
	short := []u8{len: 15}
	c.encrypt_block(block, &short) or {
		assert err.msg() == 'aes: block output must be at least 16 bytes, got 15'
		error_count++
	}
	c.decrypt_block(short, &block) or {
		assert err.msg() == 'aes: block input must be at least 16 bytes, got 15'
		error_count++
	}
	data := []u8{len: 20}
	c.cbc_decrypt_blocks(&block, data, &data) or {
		assert err.msg() == 'aes: CBC input must be a multiple of 16 bytes, got 20'
		error_count++
	}
	c.cbc_encrypt_blocks(&short, block, &block) or {
		assert err.msg() == 'aes: CBC IV must be 16 bytes, got 15'
		error_count++
	}
	c.cbc_encrypt_blocks(&block, data.slice_view(0, 16), &short) or {
		assert err.msg() == 'aes: CBC output must be at least 16 bytes, got 15'
		error_count++
	}
	ctr := aes.make_ctr(key, block) or { panic(err.msg()) }
	ctr.xor_key_stream(block, &short) or {
		assert err.msg() == 'aes: CTR output must be at least 16 bytes, got 15'
		error_count++
	}
	assert error_count == 6
	data.free()
	short.free()
	block.free()
	key.free()
}
