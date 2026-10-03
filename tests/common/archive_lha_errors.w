$import mem
$import archive.lha

fn small_archive(al mem.Allocator) []u8 {
	w := lha.new_memory_writer(u64(0), allocator: al) or { panic(err.msg()) }
	w.add_string('a.txt', 'the quick brown fox') or { panic(err.msg()) }
	total := w.finish() or { panic(err.msg()) }
	out := []u8{len: int(total), @allocator: al}
	src := w.bytes()
	for i in 0..out.len {
		out[i] = src[i]
	}
	w.free()
	return out
}

fn reader_fail(b []u8, al mem.Allocator) bool {
	r := lha.new_bytes_reader(b, allocator: al) or { return true }
	r.free()
	return false
}

fn writer_level_fail(level int, al mem.Allocator) bool {
	w := lha.new_memory_writer(u64(0), allocator: al, header_level: level) or { return true }
	w.free()
	return false
}

fn entry_fail(r &lha.Reader, i int) bool {
	r.entry(i) or { return true }
	return false
}

fn extract_fail(r &lha.Reader, i int) bool {
	got := r.extract_to_bytes(i) or { return true }
	got.free()
	return false
}

fn not_an_archive(al mem.Allocator) {
	junk := []u8{len: 64, @allocator: al}
	for i in 0..64 {
		junk[i] = u8(i + 1)
	}

	assert reader_fail(junk, al)
	junk.free()

	empty := []u8{@allocator: al}
	r := lha.new_bytes_reader(empty, allocator: al) or { panic(err.msg()) }
	assert r.len() == 0
	r.free()
	empty.free()
}

fn invalid_checksum(al mem.Allocator) {
	a := small_archive(al)
	a[1] = a[1] ^ u8(0xFF) // level 0/1 header checksum byte
	assert reader_fail(a, al)
	a.free()
}

fn invalid_data(al mem.Allocator) {
	src := []u8{len: 4000, @allocator: al}
	p :: 'lha invalid or damaged compressed data '
	b :: &u8(p.str)
	for i in 0..4000 {
		src[i] = b[i % int(p.len)]
	}
	w := lha.new_memory_writer(u64(0), allocator: al) or { panic(err.msg()) }
	w.add_bytes('packed.bin', src) or { panic(err.msg()) }
	total := w.finish() or { panic(err.msg()) }
	a := []u8{len: int(total), @allocator: al}
	view := w.bytes()
	for i in 0..a.len {
		a[i] = view[i]
	}
	w.free()

	a[a.len - 8] = a[a.len - 8] ^ u8(0xA5)
	r := lha.new_bytes_reader(a, allocator: al) or { panic(err.msg()) }
	assert r.len() == 1
	failed := false
	r.test_all() or { failed = true }
	assert failed
	r.free()

	a.free()
	src.free()
}

fn out_of_range(al mem.Allocator) {
	a := small_archive(al)
	r := lha.new_bytes_reader(a, allocator: al) or { panic(err.msg()) }
	assert r.len() == 1

	failed := false
	r.entry(-1) or { failed = true }
	assert failed
	failed = false
	r.entry(1) or { failed = true }
	assert failed
	failed = false
	r.extract_to_bytes(9) or { failed = true }
	assert failed
	assert !entry_fail(r, 0)
	hit := r.find('a.txt') or { panic('a.txt is missing') }
	assert hit.name == 'a.txt'
	assert r.index_of('missing.txt') == -1
	r.free()
	a.free()
}

fn unsafe_paths(al mem.Allocator) {
	w := lha.new_memory_writer(u64(0), allocator: al) or { panic(err.msg()) }
	w.add_string('../escape.txt', 'nope') or { panic(err.msg()) }
	total := w.finish() or { panic(err.msg()) }
	a := []u8{len: int(total), @allocator: al}
	view := w.bytes()
	for i in 0..a.len {
		a[i] = view[i]
	}
	w.free()

	r := lha.new_bytes_reader(a, allocator: al) or { panic(err.msg()) }
	assert r.entry(0) or { panic(err.msg()) }.name == '../escape.txt'
	failed := false
	r.extract_all('/tmp') or { failed = true }
	assert failed
	r.free()
	a.free()
}

fn writer_no_no(al mem.Allocator) {
	w := lha.new_memory_writer(u64(0), allocator: al) or { panic(err.msg()) }
	failed := false
	w.add_string('', 'no name') or { failed = true }
	assert failed
	failed = false
	w.add_string('a.txt', 'x', method: .lh2) or { failed = true }
	assert failed
	failed = false
	w.add_dir('') or { failed = true }
	assert failed
	w.finish() or { panic(err.msg()) }
	// Nothing should be able to add to finished archive
	failed = false
	w.add_string('late.txt', 'x') or { failed = true }
	assert failed
	failed = false
	w.finish() or { failed = true }
	assert failed
	w.free()

	// Check that only header level 0, 1 and 2 can be constructed
	assert writer_level_fail(3, al)
	assert !writer_level_fail(2, al)
}

fn long_name_needs_level2(al mem.Allocator) {
	buf := []u8{len: 300, @allocator: al}
	for i in 0..300 {
		buf[i] = u8(97 + (i % 26))
	}
	name := string{
		str: &u8(buf.data)
		len: u32(300)
	}
	w := lha.new_memory_writer(u64(0), allocator: al, header_level: 1) or { panic(err.msg()) }
	failed := false
	w.add_string(name, 'too long for a level 1 header') or { failed = true }
	assert failed
	w.free()

	w2 := lha.new_memory_writer(u64(0), allocator: al, header_level: 2) or { panic(err.msg()) }
	w2.add_string(name, 'a level 2 header has room') or { panic(err.msg()) }
	total := w2.finish() or { panic(err.msg()) }
	a := []u8{len: int(total), @allocator: al}
	view := w2.bytes()
	for i in 0..a.len {
		a[i] = view[i]
	}
	w2.free()

	r := lha.new_bytes_reader(a, allocator: al) or { panic(err.msg()) }
	assert r.len() == 1
	e := r.entry(0) or { panic(err.msg()) }
	assert e.name.len == u32(300)
	r.test_all() or { panic(err.msg()) }
	r.free()
	a.free()
	buf.free()
}

// TODO: turn into a W _test.w
fn main() {
	al := mem.default_allocator()
	not_an_archive(al)
	invalid_checksum(al)
	invalid_data(al)
	out_of_range(al)
	unsafe_paths(al)
	writer_no_no(al)
	long_name_needs_level2(al)
}
