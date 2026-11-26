$import mem
$import os
$import encoding.binary
$import archive.zip
$import w.build.android.env

fn find_zipalign(a mem.Allocator) string {
	host := env.detect(a)
	version := host.sdk.default_build_tools_version()
	if version == '' {
		return ''
	}
	return host.sdk.build_tool(version, 'zipalign', false)
}

fn payload(n int, seed int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	x := u32(seed)
	for i in 0..n {
		x = x * u32(1103515245) + u32(12345)
		b[i] = u8(x >> u32(24))
	}
	return b
}

fn text(n int, al mem.Allocator) []u8 {
	b := []u8{len: n, @allocator: al}
	for i in 0..n {
		b[i] = u8(97 + (i % 7))
	}
	return b
}

fn android_align_of(buf []u8, r &zip.Reader, i int) int {
	e :: r.entry(i) or { return -1 }
	at :: int(e.local_offset)
	p :: &u8(buf.data)
	nlen :: int(binary.read_le_u16_ptr(p, at + 26))
	xlen :: int(binary.read_le_u16_ptr(p, at + 28))
	x := at + 30 + nlen
	end :: x + xlen
	for x + 4 <= end {
		id :: binary.read_le_u16_ptr(p, x)
		size :: int(binary.read_le_u16_ptr(p, x + 2))
		if id == u16(0xD935) {
			return int(binary.read_le_u16_ptr(p, x + 4))
		}
		x = x + 4 + size
	}
	return 0
}

fn check_aligned(r &zip.Reader, first int, so_align u64) ! {
	for i in first..r.len() {
		e :: r.entry(i)!
		if e.method != u16(0) {
			continue
		}
		at :: r.entry_data_offset(i)!
		want := u64(4)
		if e.name.ends_with('.so') {
			want = so_align
		}
		assert at % want == u64(0), '${e.name} at ${at} is not aligned to ${want}'
	}
	return
}

fn write_sample(opts zip.Options, al mem.Allocator) !&zip.Writer {
	w := zip.new_memory_writer(u64(0), opts)!
	w.add_string('a', 'x', method: .stored)!
	w.add_bytes('ab.bin', payload(333, 1, al), method: .stored)!
	w.add_bytes('lib/arm64-v8a/libmain.so', payload(5000, 2, al), method: .stored)!
	w.add_bytes('text.txt', text(4000, al))!
	// uncompressable data should fall back to "stored" after deflation
	w.add_bytes('noise.bin', payload(777, 3, al))!
	w.add_dir('res')!
	w.add_bytes('lib/x86/libfoo.so', payload(100, 4, al), method: .stored)!
	w.add_bytes('page.bin', payload(10, 6, al), method: .stored, align: 4096)!
	w.finish()!
	return w
}

fn test_aligned_entries() ! {
	al := mem.default_allocator()
	w := write_sample(zip.Options{
		allocator: al
		align:     4
		align_so:  16384
	}, al)!
	defer {
		w.free()
	}
	buf :: w.bytes()
	r := zip.new_bytes_reader(buf, allocator: al)!
	defer {
		r.free()
	}
	assert r.len() == 8
	r.test_all()!
	assert r.entry(4)!.method == u16(0)
	assert r.entry(3)!.method == u16(8)
	for i in 0..r.len() {
		e :: r.entry(i)!
		at :: r.entry_data_offset(i)!
		if e.name == 'page.bin' {
			assert at % u64(4096) == u64(0)
			assert android_align_of(buf, r, i) == 4096
			continue
		}
		if e.method == u16(0) {
			want := if e.name.ends_with('.so') { u64(16384) } else { u64(4) }
			assert at % want == u64(0), '${e.name} at ${at}'
			assert android_align_of(buf, r, i) == int(want)
		} else {
			assert android_align_of(buf, r, i) == 0
		}
	}
	data :: r.extract_to_bytes(r.index_of('lib/arm64-v8a/libmain.so'))!
	assert data == payload(5000, 2, al)
	noise :: r.extract_to_bytes(r.index_of('noise.bin'))!
	assert noise == payload(777, 3, al)
}

fn test_no_alignment_by_default() ! {
	al := mem.default_allocator()
	w := zip.new_memory_writer(u64(0), allocator: al)!
	defer {
		w.free()
	}
	w.add_string('a', 'x', method: .stored)!
	w.add_string('bc', 'y', method: .stored)!
	w.finish()!
	r := zip.new_bytes_reader(w.bytes(), allocator: al)!
	defer {
		r.free()
	}
	assert r.entry_data_offset(0)! == u64(31)
	assert r.entry_data_offset(1)! == u64(31 + 1 + 32)
}

fn test_entry_without_alignment() ! {
	al := mem.default_allocator()
	w := zip.new_memory_writer(u64(0), allocator: al, align: 4)!
	defer {
		w.free()
	}
	w.add_string('a', 'x', method: .stored)!
	w.add_string('bc', 'y', method: .stored, align: 0)!
	w.finish()!
	buf :: w.bytes()
	r := zip.new_bytes_reader(buf, allocator: al)!
	defer {
		r.free()
	}

	// 30 byte header, 1 byte name, 6 byte Android extra field and 3 bytes padding
	assert r.entry_data_offset(0)! == u64(40)
	assert android_align_of(buf, r, 0) == 4
	assert r.entry_data_offset(1)! == u64(41 + 32)
	assert android_align_of(buf, r, 1) == 0
}

fn test_aligned_zip64_entries() ! {
	al := mem.default_allocator()
	w := write_sample(zip.Options{
		allocator: al
		align:     4
		align_so:  16384
		zip64:     .always
	}, al)!
	defer {
		w.free()
	}
	r := zip.new_bytes_reader(w.bytes(), allocator: al)!
	defer {
		r.free()
	}
	assert r.is_zip64()
	cd := r.central_directory()
	assert cd.end_offset > cd.offset + cd.size
	r.test_all()!
	check_aligned(r, 0, u64(16384))!
	data :: r.extract_to_bytes(r.index_of('ab.bin'))!
	assert data == payload(333, 1, al)
}

fn test_bad_alignment() ! {
	al := mem.default_allocator()
	w := zip.new_memory_writer(u64(0), allocator: al)!
	defer {
		w.free()
	}
	w.add_string('a', 'x', method: .stored, align: 65536) or {
		assert err.code == zip.c_err_unsupported
		return
	}
	assert false, 'an alignment of 65536 must fail'
}

fn test_copy_entries() ! {
	al := mem.default_allocator()
	src := write_sample(zip.Options{
		allocator: al
	}, al)!
	defer {
		src.free()
	}
	r := zip.new_bytes_reader(src.bytes(), allocator: al)!
	defer {
		r.free()
	}
	w := zip.new_memory_writer(u64(0), allocator: al, align: 4, align_so: 16384)!
	defer {
		w.free()
	}
	w.add_string('first.txt', 'odd', method: .stored, align: 0)!
	for i in 0..r.len() {
		w.copy_entry(r, i)!
	}
	w.copy_entry(r, r.index_of('text.txt'), name: 'renamed.txt')!
	w.finish()!

	copy := zip.new_bytes_reader(w.bytes(), allocator: al)!
	defer {
		copy.free()
	}
	assert copy.len() == r.len() + 2
	copy.test_all()!
	check_aligned(copy, 1, u64(16384))!
	for i in 0..r.len() {
		a :: r.entry(i)!
		b :: copy.entry(i + 1)!
		assert a.name == b.name
		assert a.method == b.method
		assert a.crc32 == b.crc32
		assert a.compressed_size == b.compressed_size
		assert a.uncompressed_size == b.uncompressed_size
		assert a.external_attrs == b.external_attrs
		assert a.dos_date == b.dos_date
	}
	renamed :: copy.extract_to_bytes(copy.index_of('renamed.txt'))!
	assert renamed == text(4000, al)
}

fn test_zipalign_accepts_archive() ! {
	al := mem.default_allocator()
	zipalign := find_zipalign(context.temp_allocator)
	if zipalign == '' || !os.exists(zipalign, al) {
		panic('no Android SDK `zipalign` found, see `wlang android doctor`')
		return
	}
	w := write_sample(zip.Options{
		allocator: al
		align:     4
		align_so:  16384
	}, al)!
	defer {
		w.free()
	}
	base :: os.w_tmp_dir(al)
	path :: os.join_path_single(base, 'archive_zip_align_${os.getpid()}.zip'@(al), al)
	os.write_bytes(path, w.bytes(), al)!
	defer {
		os.rm(path, al) or {}
	}

	// `-p` checks `.so` entries at 4 KiB, `-P 16` (build-tools >= 35) at 16 KiB
	res :: os.execute('${zipalign} -c -p 4 ${path}'@(al), al)
	assert res.exit_code == 0, res.output
	res16 :: os.execute('${zipalign} -c -P 16 4 ${path}'@(al), al)
	if !res16.output.contains('Usage') && !res16.output.contains('invalid option') {
		assert res16.exit_code == 0, res16.output
	}
	return
}
