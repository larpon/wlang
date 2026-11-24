$import crypto.hmac
$import crypto.md5
$import encoding.hex

fn md5_hex(s string) string {
	out := md5.sum(s.bytes())
	res :: hex.encode(out)
	out.free()
	return res
}

fn test_rfc1321_vectors() {
	assert md5_hex('') == 'd41d8cd98f00b204e9800998ecf8427e'
	assert md5_hex('a') == '0cc175b9c0f1b6a831c399e269772661'
	assert md5_hex('abc') == '900150983cd24fb0d6963f7d28e17f72'
	assert md5_hex('message digest') == 'f96b697d7cb7938d525a2f31aaf161d0'
	assert md5_hex('abcdefghijklmnopqrstuvwxyz') == 'c3fcd3d76192e4007dfb496cca67e13b'
	assert md5_hex('ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789') == 'd174ab98d277d9f5a5611c2c9f419d9f'
	assert md5_hex('12345678901234567890123456789012345678901234567890123456789012345678901234567890') == '57edf4a22be3c955ac49da2e2107b67a'
}

fn test_split_writes_match_one_write() {
	data := []u8{len: 1000}
	for i in 0..data.len {
		data[i] = u8(i * 7 + 3)
	}
	for n in [0, 1, 55, 56, 63, 64, 65, 127, 128, 129, 999, 1000] {
		part := data.slice_view(0, n)
		want := md5.sum(part)
		h := md5.make_hasher()
		h.write(part.slice_view(0, n / 3))
		h.write(part.slice_view(n / 3, n))
		got := []u8{len: md5.size}
		h.sum(&got) or { panic(err.msg()) }
		assert hex.encode(got) == hex.encode(want)
		got.free()
		want.free()
	}
	data.free()
}

fn test_digest_does_not_change_hasher() {
	h := md5.make_hasher()
	h.write('ab'.bytes())
	first :: h.digest()
	second :: h.digest()
	assert first == second
	h.write_byte(u8(`c`))
	got := []u8{len: md5.size}
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == '900150983cd24fb0d6963f7d28e17f72'
	h.reset()
	h.sum(&got) or { panic(err.msg()) }
	assert hex.encode(got) == 'd41d8cd98f00b204e9800998ecf8427e'
	got.free()
}

fn test_hmac_md5() {
	// RFC 2104 test case 2
	out := []u8{len: md5.size}
	hmac.hmac(md5.make_hasher(), 'Jefe'.bytes(), 'what do ya want for nothing?'.bytes(), &out) or { panic(err.msg()) }
	assert hex.encode(out) == '750c783e6ab0b503eaa86e310a5db738'
	out.free()
}

fn test_sum_output_too_short() {
	h := md5.make_hasher()
	out := []u8{len: 15}
	h.sum(&out) or {
		assert err.msg() == 'md5: digest output must be at least ${md5.make_hasher().size()} bytes, got 15'
		out.free()
		return
	}
	assert false
}
