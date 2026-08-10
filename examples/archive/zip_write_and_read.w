// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import hash.crc
$import archive.zip

struct Steps {
	added     int
	extracted int
}

// on_progress is called while entries are compressed and decompressed.
//
// Returning `false` will cancel the operation and the call that started it will fail with `zip.c_err_cancelled`
fn on_progress(p zip.Progress, user_data &void) bool {
	s := &Steps(user_data)
	if p.op == .add {
		s.added = s.added + 1
	} else if p.op == .extract {
		s.extracted = s.extracted + 1
	}
	return true
}

fn sample(n int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	line :: 'the quick brown fox jumps over the lazy dog. '
	for i in 0..n {
		b[i] = line.at(i % int(line.len))
	}
	return b
}

fn build(al mem.Allocator, steps &Steps) ![]u8 {
	text :: sample(20000, al)

	w := zip.new_memory_writer(u64(0),
		allocator:   al
		level:       6
		on_progress: on_progress
		user_data:   steps
	)!
	w.add_string('readme.txt', 'written by the W archive.zip module')!
	w.add_dir('docs')!
	w.add_bytes('docs/notes.txt', text, comment: 'the sample text')!
	// `.stored` can be used to store an entry uncompressed. This can be useful, as an example, for saving CPU cycles
	// when compressing files that are already compressed (images, audio, other archives etc.)
	w.add_bytes('docs/notes.raw', text, method: .stored)!
	w.set_comment('example archive')!

	size :: w.finish()!
	println('built a ${size} byte archive with ${w.len()} entries')

	// When writing to memory buffers, the writer owns the internal buffer used, so remember to do a clone/copy before releasing it!
	bytes :: w.bytes()
	out :: bytes.clone(al)
	w.free()
	text.free()
	return out
}

fn inspect(archive []u8, al mem.Allocator, steps &Steps) ! {
	r := zip.new_bytes_reader(archive,
		allocator:   al
		on_progress: on_progress
		user_data:   steps
	)!
	println('comment: ${r.archive_comment()}')
	println('entries:')
	for i in 0..r.len() {
		e :: r.entry(i)!
		kind :: if e.is_dir { 'dir ' } else { 'file' }
		println('  ${kind} ${e.name} ${e.uncompressed_size} -> ${e.compressed_size} (${e.method_name()})')
	}

	// Test all entries CRC-32 sums against the header
	r.test_all()!
	println('all ${r.len()} entries pass their CRC-32 check')

	i :: r.index_of('docs/notes.txt')
	body :: r.extract_to_bytes(i)!
	println('docs/notes.txt extracted: ${body.len} bytes, crc ${crc.crc32_bytes(body).hex()}')
	body.free()
	r.free()
}

fn main() {
	al := mem.default_allocator()
	steps := &Steps{
		added:     0
		extracted: 0
	}

	archive := build(al, steps) or { panic('building failed: ${err.msg()}') }
	inspect(archive, al, steps) or { panic('reading failed: ${err.msg()}') }
	println('progress callback saw ${steps.added} add and ${steps.extracted} extract steps')
	archive.free()
	al.free(steps)
}
