$import crypto.des
$import encoding.hex

c_triple_key :: '0123456789abcdef23456789abcdef01456789abcdef0123' // NIST SP 800-67 example key
c_iv :: '1234567890abcdef' // IV of the CBC tests
c_fox :: 'The quick brown fox jumps over the lazy dog'

fn des_encrypt_hex(key_hex string, plain_hex string) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	block := hex.decode(plain_hex) or { panic(err.msg()) }
	c :: des.make_cipher(key) or { panic(err.msg()) }
	c.encrypt_block(block, &block) or { panic(err.msg()) }
	res :: hex.encode(block)
	c.decrypt_block(block, &block) or { panic(err.msg()) }
	assert hex.encode(block) == plain_hex
	key.free()
	block.free()
	return res
}

fn triple_cbc_encrypt_hex(key_hex string, plain []u8) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	iv := hex.decode(c_iv) or { panic(err.msg()) }
	out := des.triple_cbc_encrypt(key, iv, plain) or { panic(err.msg()) }
	res :: hex.encode(out)
	back := des.triple_cbc_decrypt(key, iv, out) or { panic(err.msg()) }
	assert back == plain
	key.free()
	iv.free()
	out.free()
	back.free()
	return res
}

fn triple_cbc_decrypt_error(data_hex string) string {
	key := hex.decode(c_triple_key) or { panic(err.msg()) }
	iv := hex.decode(c_iv) or { panic(err.msg()) }
	data := hex.decode(data_hex) or { panic(err.msg()) }
	plain := des.triple_cbc_decrypt(key, iv, data) or {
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

fn test_des_vectors() {
	assert des_encrypt_hex('133457799bbcdff1', '0123456789abcdef') == '85e813540f0ab405'
	assert des_encrypt_hex('0e329232ea6d0d73', '8787878787878787') == '0000000000000000'
	assert des_encrypt_hex('0000000000000000', '0000000000000000') == '8ca64de9c1b123a7'
}

fn test_triple_des_sp800_67_example() {
	key := hex.decode(c_triple_key) or { panic(err.msg()) }
	data := 'The qufck brown fox jump'.bytes()
	c :: des.make_triple_cipher(key) or { panic(err.msg()) }
	for start := 0; start < data.len; start += des.block_size {
		block := data.slice_view(start, start + des.block_size)
		c.encrypt_block(block, &block) or { panic(err.msg()) }
	}
	assert hex.encode(data) == 'a826fd8ce53b855fcce21c8112256fe668d5c05dd9b6b900'
	for start := 0; start < data.len; start += des.block_size {
		block := data.slice_view(start, start + des.block_size)
		c.decrypt_block(block, &block) or { panic(err.msg()) }
	}
	assert data.bytestr() == 'The qufck brown fox jump'
	key.free()
	data.free()
}

fn test_triple_cbc() {
	// expected values from `openssl enc -des-ede3-cbc` and `-des-ede-cbc -K <key> -iv <iv>`
	assert triple_cbc_encrypt_hex(c_triple_key, c_fox.bytes()) == '5ba523a59a5109710da06400f058192a743dc4df1c592655aa25ac89162263a0d5d823257bf02dcd542def5f70fc2712'
	assert triple_cbc_encrypt_hex(c_triple_key, []u8{}) == '514d6ee4845e3868'
	assert triple_cbc_encrypt_hex('0123456789abcdef23456789abcdef01', c_fox.bytes()) == '4b3ea8ed70c4dce545834c063e90b68d66332e9a287dcf0829100a2746d03b138b6cfebfa81100579c769c2e6a502111'
}

fn test_triple_cbc_decrypt_errors() {
	assert triple_cbc_decrypt_error('') == 'des: CBC data must be a positive multiple of 8 bytes, got 0'
	assert triple_cbc_decrypt_error('514d6ee4845e38') == 'des: CBC data must be a positive multiple of 8 bytes, got 7'
	// the first block of the CBC fox data alone decrypts to "The quic", which ends in no padding
	assert triple_cbc_decrypt_error('5ba523a59a510971') == 'des: wrong CBC padding'
}

fn test_key_lengths() {
	key := []u8{len: 7}
	des.make_cipher(key) or {
		assert err.msg() == 'des: key must be 8 bytes, got 7'
		key.free()
		return
	}
	assert false
}

fn test_triple_key_lengths() {
	key := []u8{len: 8}
	des.make_triple_cipher(key) or {
		assert err.msg() == 'des: Triple DES key must be 16 or 24 bytes, got 8'
		key.free()
		return
	}
	assert false
}

fn test_block_length_errors() {
	error_count := 0
	key := []u8{len: 8}
	c :: des.make_cipher(key) or { panic(err.msg()) }
	block := []u8{len: 8}
	short := []u8{len: 7}
	c.encrypt_block(block, &short) or {
		assert err.msg() == 'des: block output must be at least 8 bytes, got 7'
		error_count++
	}
	c.decrypt_block(short, &block) or {
		assert err.msg() == 'des: block input must be at least 8 bytes, got 7'
		error_count++
	}
	triple_key := []u8{len: 24}
	triple :: des.make_triple_cipher(triple_key) or { panic(err.msg()) }
	triple.encrypt_block(short, &block) or {
		assert err.msg() == 'des: block input must be at least 8 bytes, got 7'
		error_count++
	}
	triple.decrypt_block(block, &short) or {
		assert err.msg() == 'des: block output must be at least 8 bytes, got 7'
		error_count++
	}
	assert error_count == 4
	triple_key.free()
	short.free()
	block.free()
	key.free()
}
