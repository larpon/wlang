$import crypto.sha3
$import encoding.hex

fn hasher256_hex(data []u8) string {
	h := sha3.make_hasher256()
	h.write(data)
	out := []u8{len: sha3.size_256}
	h.sum(&out) or { panic(err.msg()) }
	res :: hex.encode(out)
	out.free()
	return res
}

fn test_hasher_matches_digest() {
	data := []u8{len: 1000}
	for i in 0..data.len {
		data[i] = u8(i * 7 + 3)
	}

	for n in [0, 1, 3, 135, 136, 137, 271, 272, 273, 999] {
		part := data.slice_view(0, n)
		want := sha3.sum256(part)
		assert hasher256_hex(part) == hex.encode(want)
		want.free()
	}

	h := sha3.make_hasher256()
	h.write(data.slice_view(0, 100))
	h.write(data.slice_view(100, 137))
	h.write(data.slice_view(137, 1000))
	out := []u8{len: sha3.size_256}
	h.sum(&out) or { panic(err.msg()) }
	assert hex.encode(out) == hasher256_hex(data)
	out.free()
	data.free()
}

fn test_hasher_sizes() {
	input := 'abc'.bytes()
	hashers := [sha3.make_hasher224(), sha3.make_hasher256(), sha3.make_hasher384(), sha3.make_hasher512()]
	sums := [sha3.sum224(input), sha3.sum256(input), sha3.sum384(input), sha3.sum512(input)]
	for i in 0..hashers.len {
		h := hashers[i]
		h.write(input)
		out := []u8{len: h.size()}
		h.sum(&out) or { panic(err.msg()) }
		assert out == sums[i]
		out.free()
		sums[i].free()
	}
	assert hasher256_hex(input) == '3a985da74fe225b2045c172d6bd390bd855f086e3e9d525b46bfe24511431532'
	hashers.free()
	sums.free()
	input.free()
}

fn test_zero_value_hasher_is_sha3_256() {
	h := sha3.Hasher{}
	h.write('abc'.bytes())
	out := []u8{len: sha3.size_256}
	h.sum(&out) or { panic(err.msg()) }
	assert hex.encode(out) == hasher256_hex('abc'.bytes())
	short := []u8{len: 31}
	h.sum(&short) or {
		assert err.msg() == 'sha3: digest output must be at least 32 bytes, got 31'
		short.free()
		out.free()
		return
	}
	assert false
}
