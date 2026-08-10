$import mem
$import compress.huffman

fn walk_msb(h &huffman.Decode, bits []u8, at []int) int {
	if h.single >= 0 {
		return h.single
	}
	code := 0
	first := 0
	index := 0
	for l in 1..huffman.c_max_code_bits + 1 {
		code = code | int(bits[at[0]])
		at[0] = at[0] + 1
		cnt :: int(h.count[l])
		if code - first < cnt {
			return int(h.symbol[index + (code - first)])
		}
		index = index + cnt
		first = (first + cnt) << 1
		code = code << 1
	}
	return -1
}

fn bits_of(out []u8, at int, v int, n int) int {
	for k in 0..n {
		out[at + k] = u8((v >> (n - 1 - k)) & 1)
	}
	return at + n
}

fn canonical_codes(al mem.Allocator) ! {
	lens := []u8{len: 8, @allocator: al}

	lens[0] = u8(2)
	lens[1] = u8(2)
	lens[2] = u8(3)
	lens[3] = u8(3)
	lens[4] = u8(4)
	lens[5] = u8(4)
	lens[6] = u8(4)
	lens[7] = u8(4)

	h :: huffman.new_decode(8, 4, false, al)!
	h.build(&u8(lens.data), 8)!
	assert h.maxlen == 4
	assert h.single == -1
	assert int(h.count[2]) == 2
	assert int(h.count[4]) == 4

	e :: huffman.new_enc(8, has_single: true, allocator: al)!
	e.n = 8
	for i in 0..8 {
		e.len[i] = lens[i]
	}
	e.assign_codes()

	buf := []u8{len: 64, @allocator: al}
	at := []int{len: 1, @allocator: al}
	for s in 0..8 {
		n :: bits_of(buf, 0, int(e.code[s]), int(e.len[s]))
		at[0] = 0
		got :: walk_msb(h, buf, at)
		assert got == s
		assert at[0] == n
	}
	at.free()
	buf.free()
	e.free()
	h.free()
	lens.free()
}

fn reversed_codes(al mem.Allocator) ! {
	plain :: huffman.new_enc(8, allocator: al)!
	rev :: huffman.new_enc(8, reversed: true, allocator: al)!
	plain.clear_freq(8)
	rev.clear_freq(8)
	for i in 0..8 {
		f :: u32(1 << (7 - i))
		plain.freq[i] = f
		rev.freq[i] = f
	}
	plain.build(huffman.c_max_code_bits)
	rev.build(huffman.c_max_code_bits)
	for i in 0..8 {
		assert plain.len[i] == rev.len[i]
		l :: int(plain.len[i])
		assert int(rev.code[i]) == huffman.reverse_bits(int(plain.code[i]), l)
	}

	h :: huffman.new_decode(8, 4, true, al)!
	h.build(plain.len, 8)!
	for i in 0..8 {
		l :: int(plain.len[i])
		if l <= 4 {
			idx :: huffman.reverse_bits(int(plain.code[i]), l)
			ent :: h.fast[idx]
			assert int(ent) >> h.fast_bits == l
			assert int(ent & h.fast_mask) == i
		}
	}
	h.free()
	rev.free()
	plain.free()
}

fn single_symbol(al mem.Allocator) ! {
	lha_side :: huffman.new_enc(16, has_single: true, allocator: al)!
	lha_side.clear_freq(16)
	lha_side.freq[9] = u32(5)
	lha_side.build(huffman.c_max_code_bits)
	assert lha_side.single == 9
	assert lha_side.len[9] == u8(0)

	zip_side :: huffman.new_enc(16, reversed: true, allocator: al)!
	zip_side.clear_freq(16)
	zip_side.freq[9] = u32(5)
	zip_side.build(huffman.c_max_code_bits)
	assert zip_side.single == -1
	assert zip_side.len[9] == u8(1)
	assert zip_side.len[0] == u8(1)

	h :: huffman.new_decode(16, 4, false, al)!
	h.set_single(9)
	assert h.single == 9
	h.free()
	zip_side.free()
	lha_side.free()
}

fn length_limit(al mem.Allocator) ! {
	n :: 40
	e :: huffman.new_enc(n, has_single: true, allocator: al)!
	e.clear_freq(n)
	a := u32(1)
	b := u32(1)
	for i in 0..n {
		e.freq[i] = a
		c :: a + b
		a = b
		b = c
	}
	e.build(9)
	assert e.maxlen <= 9
	total := u64(0)
	for i in 0..n {
		if e.len[i] != u8(0) {
			total = total + (u64(1) << u64(9 - int(e.len[i])))
		}
	}
	assert total == u64(1) << u64(9)
	e.free()
}

fn invalid_tables(al mem.Allocator) ! {
	h :: huffman.new_decode(8, 4, false, al)!
	lens := []u8{len: 8, @allocator: al}

	for i in 0..8 {
		lens[i] = u8(0)
	}
	lens[0] = u8(1)
	lens[1] = u8(1)
	lens[2] = u8(1)
	failed := false
	h.build(&u8(lens.data), 8) or { failed = true }
	assert failed

	for i in 0..8 {
		lens[i] = u8(0)
	}
	lens[0] = u8(2)
	lens[1] = u8(2)
	failed = false
	h.build(&u8(lens.data), 8) or { failed = true }
	assert failed

	for i in 0..8 {
		lens[i] = u8(0)
	}
	lens[3] = u8(1)
	h.build(&u8(lens.data), 8)!

	// Longer than the format limit
	lens[3] = u8(17)
	failed = false
	h.build(&u8(lens.data), 8) or { failed = true }
	assert failed

	failed = false
	h.build(&u8(lens.data), 9) or { failed = true }
	assert failed

	lens.free()
	h.free()
}

// TODO: turn into a W _test.w
fn main() {
	al := mem.default_allocator()
	canonical_codes(al) or { panic(err.msg()) }
	reversed_codes(al) or { panic(err.msg()) }
	single_symbol(al) or { panic(err.msg()) }
	length_limit(al) or { panic(err.msg()) }
	invalid_tables(al) or { panic(err.msg()) }
}
