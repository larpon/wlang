$import crypto.rc2
$import encoding.hex

c_iv :: '1234567890abcdef' // IV of the CBC tests
c_fox :: 'The quick brown fox jumps over the lazy dog'

fn encrypt_block_hex(key_hex string, effective_bits int, plain_hex string) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	block := hex.decode(plain_hex) or { panic(err.msg()) }
	c :: rc2.make_cipher(key, effective_bits) or { panic(err.msg()) }
	c.encrypt_block(block, &block) or { panic(err.msg()) }
	res :: hex.encode(block)
	c.decrypt_block(block, &block) or { panic(err.msg()) }
	assert hex.encode(block) == plain_hex
	key.free()
	block.free()
	return res
}

fn cbc_encrypt_hex(key_hex string, effective_bits int, plain []u8) string {
	key := hex.decode(key_hex) or { panic(err.msg()) }
	iv := hex.decode(c_iv) or { panic(err.msg()) }
	out := rc2.cbc_encrypt(key, effective_bits, iv, plain) or { panic(err.msg()) }
	res :: hex.encode(out)
	back := rc2.cbc_decrypt(key, effective_bits, iv, out) or { panic(err.msg()) }
	assert back == plain
	key.free()
	iv.free()
	out.free()
	back.free()
	return res
}

fn cbc_decrypt_error(data_hex string) string {
	key := hex.decode('0102030405') or { panic(err.msg()) }
	iv := hex.decode(c_iv) or { panic(err.msg()) }
	data := hex.decode(data_hex) or { panic(err.msg()) }
	plain := rc2.cbc_decrypt(key, 40, iv, data) or {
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

fn test_rfc2268_vectors() {
	assert encrypt_block_hex('0000000000000000', 63, '0000000000000000') == 'ebb773f993278eff'
	assert encrypt_block_hex('ffffffffffffffff', 64, 'ffffffffffffffff') == '278b27e42e2f0d49'
	assert encrypt_block_hex('3000000000000000', 64, '1000000000000001') == '30649edf9be7d2c2'
	assert encrypt_block_hex('88', 64, '0000000000000000') == '61a8a244adacccf0'
	assert encrypt_block_hex('88bca90e90875a', 64, '0000000000000000') == '6ccf4308974c267f'
	assert encrypt_block_hex('88bca90e90875a7f0f79c384627bafb2', 64, '0000000000000000') == '1a807d272bbe5db1'
	assert encrypt_block_hex('88bca90e90875a7f0f79c384627bafb2', 128, '0000000000000000') == '2269552ab0f85ca6'
	assert encrypt_block_hex('88bca90e90875a7f0f79c384627bafb216f80a6f85920584c42fceb0be255daf1e', 129, '0000000000000000') == '5b78d3a43dfff1f1'
}

fn test_cbc() {
	// expected values from `openssl enc -rc2-40-cbc`, `-rc2-64-cbc` and `-rc2-cbc -K <key> -iv <iv>`
	assert cbc_encrypt_hex('0102030405', 40, c_fox.bytes()) == '7d6ea2de67b7a5f9b36a1c41cdb4e487bc763843180157773f1bbc95717199b0fc7487b0f5fa142b5cd6a49351aef301'
	assert cbc_encrypt_hex('0001020304050607', 64, c_fox.bytes()) == 'ba01d7e3911b64733ed40a7e687d9b68f35a6dc7612ae59bc13f0159dd954cf465e813b6322924c1ab849431ea4495b9'
	assert cbc_encrypt_hex('000102030405060708090a0b0c0d0e0f', 128, c_fox.bytes()) == '4b29fb2b4d53fd89ca4d1a9ca50a5ebb797b9a54e3fa11436d435e290983ab88347e69fd6c45a32ce5af5109b4ecf700'
	assert cbc_encrypt_hex('0102030405', 40, []u8{}).len == 16
}

fn test_cbc_decrypt_errors() {
	assert cbc_decrypt_error('') == 'rc2: CBC data must be a positive multiple of 8 bytes, got 0'
	assert cbc_decrypt_error('7d6ea2de67b7a5') == 'rc2: CBC data must be a positive multiple of 8 bytes, got 7'
	// first block of the RC2-40 CBC fox data alone decrypts to "The quic"
	assert cbc_decrypt_error('7d6ea2de67b7a5f9') == 'rc2: wrong CBC padding'
}

fn test_key_lengths() {
	key := []u8{}
	rc2.make_cipher(key, 40) or {
		assert err.msg() == 'rc2: key must be 1 to 128 bytes, got 0'
		return
	}
	assert false
}

fn test_effective_bits() {
	key := []u8{len: 5}
	rc2.make_cipher(key, 0) or {
		assert err.msg() == 'rc2: effective key bits must be 1 to 1024, got 0'
		key.free()
		return
	}
	assert false
}

fn test_block_length_errors() {
	error_count := 0
	key := []u8{len: 8}
	c :: rc2.make_cipher(key, 64) or { panic(err.msg()) }
	block := []u8{len: 8}
	short := []u8{len: 7}
	c.encrypt_block(block, &short) or {
		assert err.msg() == 'rc2: block output must be at least 8 bytes, got 7'
		error_count++
	}
	c.decrypt_block(short, &block) or {
		assert err.msg() == 'rc2: block input must be at least 8 bytes, got 7'
		error_count++
	}
	assert error_count == 2
	short.free()
	block.free()
	key.free()
}
