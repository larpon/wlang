$import mem
$import archive.lha
$import hash.crc

fn repeated(n int, al mem.Allocator) []u8 {
	phrase :: 'W is a manually memory managed language '
	b := []u8{len: n, @allocator: al}
	p :: &u8(phrase.str)
	for i in 0..n {
		b[i] = p[i % int(phrase.len)]
	}
	return b
}

fn noisy(n int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	x := u32(123456789)
	for i in 0..n {
		x = x * u32(1103515245) + u32(12345)
		b[i] = u8(x >> u32(16))
	}
	return b
}

fn same(a []u8, b []u8) bool {
	if a.len != b.len {
		return false
	}
	for i in 0..a.len {
		if a[i] != b[i] {
			return false
		}
	}
	return true
}

fn to_from(src []u8, m lha.Method, level int, al mem.Allocator) !u64 {
	packed :: lha.encode_bytes(src, m, allocator: al, level: level)!
	back :: lha.decode_bytes(packed, u64(src.len), m, allocator: al)!
	assert same(src, back)
	n :: u64(packed.len)
	packed.free()
	back.free()
	return n
}

fn all_methods(al mem.Allocator) ! {
	text :: repeated(2500, al)
	rnd :: noisy(800, al)
	flat := []u8{len: 1000, @allocator: al}
	for i in 0..1000 {
		flat[i] = u8(65)
	}
	empty := []u8{@allocator: al}
	one := []u8{len: 1, @allocator: al}
	one[0] = u8(7)

	for m in [lha.Method.lh1, lha.Method.lh4, lha.Method.lh5, lha.Method.lh6, lha.Method.lh7] {
		packed :: to_from(text, m, 6, al)!
		assert packed < u64(text.len) / u64(10)

		flat_packed :: to_from(flat, m, 6, al)!
		assert flat_packed < u64(64)

		to_from(rnd, m, 6, al)!

		to_from(empty, m, 6, al)!
		to_from(one, m, 6, al)!
	}

	for level in [0, 1, 5, 9] {
		to_from(text, lha.Method.lh5, level, al)!
		to_from(rnd, lha.Method.lh5, level, al)!
	}

	lazy :: to_from(text, lha.Method.lh5, 1, al)!
	best :: to_from(text, lha.Method.lh5, 9, al)!
	assert best <= lazy

	text.free()
	rnd.free()
	flat.free()
	one.free()
}

fn in_window(al mem.Allocator) ! {
	n :: 9000
	b := []u8{len: n, @allocator: al}
	x := u32(987654321)
	for i in 0..5000 {
		x = x * u32(1103515245) + u32(12345)
		b[i] = u8(x >> u32(16))
	}
	for i in 5000..n {
		b[i] = b[i - 5000]
	}
	for m in [lha.Method.lh1, lha.Method.lh4, lha.Method.lh5, lha.Method.lh6, lha.Method.lh7] {
		to_from(b, m, 6, al)!
	}

	small :: to_from(b, lha.Method.lh4, 6, al)!
	large :: to_from(b, lha.Method.lh7, 6, al)!
	assert large < small
	b.free()
}

fn checksums(al mem.Allocator) ! {
	src :: repeated(3000, al)
	sum :: crc.crc16_bytes(src)
	packed :: lha.encode_bytes(src, lha.Method.lh5, allocator: al)!
	back :: lha.decode_bytes(packed, u64(src.len), lha.Method.lh5, allocator: al)!
	assert crc.crc16_bytes(back) == sum
	packed.free()
	back.free()
	src.free()
}

fn encode_fail(src []u8, m lha.Method, al mem.Allocator) bool {
	packed := lha.encode_bytes(src, m, allocator: al) or { return true }
	packed.free()
	return false
}

fn decode_fail(src []u8, m lha.Method, al mem.Allocator) bool {
	back := lha.decode_bytes(src, u64(10), m, allocator: al) or { return true }
	back.free()
	return false
}

fn no_pack_methods(al mem.Allocator) ! {
	src :: repeated(100, al)

	for m in [
		lha.Method.lh0,
		lha.Method.lh2,
		lha.Method.lh3,
		lha.Method.lzs,
		lha.Method.lz5,
		lha.Method.pm2,
		lha.Method.unknown,
	] {
		assert encode_fail(src, m, al)
	}

	for m in [lha.Method.lh0, lha.Method.lz4, lha.Method.pm0, lha.Method.pm2, lha.Method.unknown] {
		assert decode_fail(src, m, al)
	}
	assert !encode_fail(src, lha.Method.lh1, al)
	assert !encode_fail(src, lha.Method.lh5, al)
	src.free()
}

// TODO: turn into a W _test.w
fn main() {
	al := mem.default_allocator()
	all_methods(al) or { panic(err.msg()) }
	in_window(al) or { panic(err.msg()) }
	checksums(al) or { panic(err.msg()) }
	no_pack_methods(al) or { panic(err.msg()) }
}
