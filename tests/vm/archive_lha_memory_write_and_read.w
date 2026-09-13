// TODO: this specific test, with `-gc none`, is known to cause relatively rare crashes in the following tests:
// tests/wbc/serialize_test.v
// tests/cmd/cmd_wlang_c_vs_vm_test.v
// tests/vm/vm_test.v
// The culprit seems to be the W VM GC but several attempts to fix it has failed due to it being hard to reproduce...
$import mem
$import archive.lha

fn payload(n int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	for i in 0..n {
		b[i] = u8((i * 17) % 241)
	}
	return b
}

fn build(level int, m lha.Method, data []u8, al mem.Allocator) ![]u8 {
	w :: lha.new_memory_writer(u64(0), allocator: al, header_level: level, method: m)!
	w.add_dir('nested', unix_mode: u16(0o040755))!
	w.add_string('readme.txt', 'lha written by W')!
	w.add_bytes('nested/payload.bin', data, unix_mode: u16(0o100600))!
	w.add_bytes('nested/stored.bin', data, method: .lh0)!
	w.add_string('empty.txt', '')!
	total :: w.finish()!
	assert total > u64(0)
	assert w.len() == 5
	out := []u8{len: int(total), @allocator: al}
	src :: w.bytes()
	for i in 0..out.len {
		out[i] = src[i]
	}
	w.free()
	return out
}

fn check(archive []u8, level int, m lha.Method, data []u8, al mem.Allocator) ! {
	r :: lha.new_bytes_reader(archive, allocator: al)!
	assert r.len() == 5
	r.test_all()!

	dir :: r.entry(0)!
	assert dir.name == 'nested/'
	assert dir.is_dir
	assert dir.method == lha.Method.lhd
	assert dir.uncompressed_size == u64(0)
	assert int(dir.header_level) == level

	i :: r.index_of('nested/payload.bin')
	assert i >= 0
	e :: r.entry(i)!
	assert !e.is_dir
	assert e.method == m
	assert e.uncompressed_size == u64(data.len)
	assert e.compressed_size < e.uncompressed_size
	assert e.has_crc

	got :: r.extract_to_bytes(i)!
	assert got.len == data.len
	for k in 0..got.len {
		assert got[k] == data[k]
	}
	got.free()

	// level 2+ headers should keep UNIX mode via the extended header
	if level == 2 {
		assert e.unix_mode == u16(0o100600)
		assert dir.unix_mode == u16(0o040755)
	}
	assert e.mode() != u16(0)

	s :: r.find('readme.txt') or { panic('readme.txt is missing') }
	assert s.uncompressed_size == u64(16)

	assert s.method == lha.Method.lh0
	text :: r.extract_to_bytes(r.index_of('readme.txt'))!
	assert text.len == 16
	assert text[0] == u8(108) // `l`
	text.free()

	stored :: r.entry(r.index_of('nested/stored.bin'))!
	assert stored.method == lha.Method.lh0
	assert stored.compressed_size == stored.uncompressed_size

	blank :: r.entry(r.index_of('empty.txt'))!
	assert blank.uncompressed_size == u64(0)
	none_bytes :: r.extract_to_bytes(r.index_of('empty.txt'))!
	assert none_bytes.len == 0
	none_bytes.free()

	assert r.index_of('nope') == -1
	assert r.total_uncompressed() == u64(2 * data.len + 16)
	r.free()
}

fn run(al mem.Allocator) ! {
	data :: payload(9000, al)
	for level in [0, 1, 2] {
		for m in [lha.Method.lh1, .lh4, .lh5, .lh6, .lh7] {
			archive :: build(level, m, data, al)!
			check(archive, level, m, data, al)!
			archive.free()
		}
	}
	data.free()
}

// TODO: turn into a W _test.w
fn main() {
	al := mem.default_allocator()
	run(al) or { panic(err.msg()) }
}
