$import mem
$import archive.zip

struct Counter {
	seen  int
	limit int
}

fn cancel_at(p zip.Progress, user &void) bool {
	c := &Counter(user)
	c.seen = c.seen + 1
	return c.seen < c.limit
}

fn opens(b []u8, al mem.Allocator) bool {
	r := zip.new_bytes_reader(b, allocator: al) or { return false }
	r.free()
	return true
}

fn has_entry(r &zip.Reader, i int) bool {
	r.entry(i) or { return false }
	return true
}

fn test_code(r &zip.Reader, i int) int {
	r.test_entry(i) or { return err.code }
	return 0
}

fn copy_of(b []u8, al mem.Allocator) []u8 {
	out := []u8{len: b.len, @allocator: al}
	for i in 0..b.len {
		out[i] = b[i]
	}
	return out
}

fn find_central(b []u8) int {
	for i in 0..b.len - 3 {
		if b[i] == u8(0x50) && b[i + 1] == u8(0x4B) && b[i + 2] == u8(0x01) && b[i + 3] == u8(0x02) {
			return i
		}
	}
	return -1
}

fn build_one(n int, al mem.Allocator) ![]u8 {
	data := []u8{len: n, @allocator: al}
	for i in 0..n {
		data[i] = u8(i % 253)
	}
	w := zip.new_memory_writer(u64(0), allocator: al)!
	w.add_bytes('x.bin', data, method: .stored)!
	w.finish()!
	out :: copy_of(w.bytes(), al)
	w.free()
	data.free()
	return out
}

fn bad_input(good []u8, al mem.Allocator) ! {
	junk := []u8{len: 100, init: 65, @allocator: al}
	assert !opens(junk, al)
	junk.free()

	tiny := []u8{len: 4, @allocator: al}
	assert !opens(tiny, al)
	tiny.free()

	assert opens(good, al)

	cut := []u8{len: good.len - 40, @allocator: al}
	for i in 0..cut.len {
		cut[i] = good[i]
	}
	assert !opens(cut, al)
	cut.free()
}

fn corruption(good []u8, al mem.Allocator) ! {
	bad := copy_of(good, al)
	bad[60] = bad[60] ^ u8(0xFF)

	r := zip.new_bytes_reader(bad, allocator: al)!
	assert test_code(r, 0) == zip.c_err_checksum
	r.free()

	r2 := zip.new_bytes_reader(bad, allocator: al, verify_crc: false)!
	assert test_code(r2, 0) == 0
	r2.free()

	bad.free()
}

fn unsupported(good []u8, al mem.Allocator) ! {
	odd := copy_of(good, al)
	cen :: find_central(odd)
	assert cen > 0
	odd[cen + 10] = u8(14) // LZMA
	odd[cen + 11] = u8(0)

	r := zip.new_bytes_reader(odd, allocator: al)!
	e :: r.entry(0)!
	assert e.method == u16(14)
	assert e.method_name() == 'lzma'
	assert test_code(r, 0) == zip.c_err_unsupported
	r.free()
	odd.free()
}

fn encrypted(good []u8, al mem.Allocator) ! {
	enc := copy_of(good, al)
	cen :: find_central(enc)
	assert cen > 0
	enc[cen + 8] = enc[cen + 8] | u8(1) // general purpose bit 0

	r := zip.new_bytes_reader(enc, allocator: al)!
	e :: r.entry(0)!
	assert e.is_encrypted
	assert test_code(r, 0) == zip.c_err_unsupported
	r.free()
	enc.free()
}

fn indexes(good []u8, al mem.Allocator) ! {
	r := zip.new_bytes_reader(good, allocator: al)!
	assert has_entry(r, 0)
	assert !has_entry(r, 1)
	assert !has_entry(r, -1)
	assert r.index_of('missing.txt') == -1
	if _ := r.find('missing.txt') {
		panic('find() must return none for a missing name')
	}
	r.free()
}

fn cancellation(al mem.Allocator) ! {
	ctr := Counter{
		seen:  0
		limit: 3
	}
	big := []u8{len: 200000, init: 97, @allocator: al}
	w := zip.new_memory_writer(u64(0),
		allocator:   al
		level:       1
		chunk_size:  4096
		on_progress: cancel_at
		user_data:   &ctr
	)!
	caught := false
	code := 0
	w.add_bytes('big.bin', big, method: .stored) or {
		caught = true
		code = err.code
	}
	assert caught
	assert code == zip.c_err_cancelled
	assert ctr.seen == 3
	w.free()
	big.free()
}

fn paths() {
	assert zip.is_safe_path('a/b.txt')
	assert zip.is_safe_path('sub/')
	assert zip.is_safe_path('a.b..c')
	assert !zip.is_safe_path('')
	assert !zip.is_safe_path('/etc/passwd')
	assert !zip.is_safe_path('\\windows\\x')
	assert !zip.is_safe_path('C:/x')
	assert !zip.is_safe_path('../escape')
	assert !zip.is_safe_path('a/../../escape')
	assert !zip.is_safe_path('a\\..\\escape')
}

fn finish_ok(w &zip.Writer) bool {
	w.finish() or { return false }
	return true
}

fn writer_guards(al mem.Allocator) ! {
	w := zip.new_memory_writer(u64(0), allocator: al)!
	rejected := false
	w.add_string('', 'x') or { rejected = true }
	assert rejected

	assert finish_ok(w)
	late := false
	w.add_string('late.txt', 'x') or { late = true }
	assert late

	assert !finish_ok(w)
	w.free()
}

fn run(al mem.Allocator) ! {
	good :: build_one(400, al)!
	bad_input(good, al)!
	corruption(good, al)!
	unsupported(good, al)!
	encrypted(good, al)!
	indexes(good, al)!
	cancellation(al)!
	paths()
	writer_guards(al)!
	good.free()
}

fn main() {
	al := mem.default_allocator()
	run(al) or { panic(err.msg()) }
}
