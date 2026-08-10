// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Writes a small `.lha` archive in memory, then reads it back and dump the contents
$import mem
$import archive.lha

fn note(al mem.Allocator) []u8 {
	line :: 'LHA packs this line over and over again, so it packs down well. '
	b := []u8{len: 4096, @allocator: al}
	p :: &u8(line.str)
	for i in 0..b.len {
		b[i] = p[i % int(line.len)]
	}
	return b
}

fn run(al mem.Allocator) ! {
	body :: note(al)
	defer {
		body.free()
	}

	w :: lha.new_memory_writer(u64(0), allocator: al, method: .lh5, header_level: 2)!
	defer {
		w.free()
	}
	w.add_dir('notes')!
	w.add_string('notes/hello.txt', 'hello from W\n')!
	w.add_bytes('notes/repeated.txt', body, unix_mode: u16(0o100644))!
	total :: w.finish()!
	println('archive: ${total} bytes, ${w.len()} entries')

	r :: lha.new_bytes_reader(w.bytes(), allocator: al)!
	defer {
		r.free()
	}
	for i in 0..r.len() {
		e :: r.entry(i)!
		kind :: if e.is_dir { 'dir ' } else { 'file' }
		println('  ${kind} ${e.method.id()} ${e.uncompressed_size} -> ${e.compressed_size} "${e.name}"')
	}
	r.test_all()!

	got :: r.extract_to_bytes(r.index_of('notes/repeated.txt'))!
	defer {
		got.free()
	}
	first :string: string{
		str: &u8(got.data)
		len: u32(63)
	}
	println('reading back ${got.len} bytes. Starting with "${first}"')
}

fn main() {
	al := mem.default_allocator()
	run(al) or { panic(err.msg()) }
}
