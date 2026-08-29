// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import io

$import mem
$import time
$import time.dos

c_max_ext_headers :: 4096

// Entry represents one member of an archive.
pub struct Entry {
	name              string // path always with `/` separators
	comment           string // entry comment
	method            Method
	compressed_size   u64
	uncompressed_size u64
	data_offset       u64 // start of compressed bytes
	header_offset     u64
	crc               u16 // CRC-16 of uncompressed data
	has_crc           bool
	header_crc        u16 // header CRC-16 (level 1 and up)
	has_header_crc    bool
	mtime             i64 // UNIX modification time
	dos_time          u16 // MS-DOS time (header level 0 and 1 only)
	dos_date          u16
	attribute         u8 // MS-DOS attribute byte
	header_level      u8
	os_id             u8
	unix_mode         u16 // `0` == no UNIX mode
	unix_uid          u16
	unix_gid          u16
	is_dir            bool
}

// method_name returns a readable name for the entry's compression method.
pub fn (e &Entry) method_name() string {
	return e.method.name()
}

// is_readable returns `true` if this module can unpack the entry.
pub fn (e &Entry) is_readable() bool {
	return e.method.is_readable()
}

// mode returns `e`'s UNIX permission, or a sane default if the archive has none.
pub fn (e &Entry) mode() u16 {
	if e.unix_mode != u16(0) {
		return e.unix_mode
	}
	return if e.is_dir { c_unix_mode_dir } else { c_unix_mode_file }
}

pub struct Reader {
	src       &io.Reader
	entries   []Entry
	hdr       &u8 // base header
	ext       &u8 // extended header
	namebuf   &u8 // base name being built
	namelen   int
	dirbuf    &u8 // directory part being built
	dirlen    int
	comment   string // entry comment
	dec       &Decoder
	opts      Options
	allocator mem.Allocator
}

fn open(src &io.Reader, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	hdr := &u8(alloc.alloc(u64(c_max_header_size)))
	ext := &u8(alloc.alloc(u64(c_max_header_size)))
	namebuf := &u8(alloc.alloc(u64(c_max_name_size)))
	dirbuf := &u8(alloc.alloc(u64(c_max_name_size)))
	r := &Reader{
		src:        src
		entries:    []Entry{@allocator: alloc}
		hdr:        hdr
		ext:        ext
		namebuf:    namebuf
		namelen:    0
		dirbuf:     dirbuf
		dirlen:     0
		comment:    str_nil()
		dec:        nil
		opts:       opts
		allocator:  alloc
		@allocator: alloc
	}
	if hdr == nil || ext == nil || namebuf == nil || dirbuf == nil {
		r.free()
		return error('lha: could not allocate header buffers', code: c_err_io)
	}
	r.read_headers() or {
		r.free()
		return err
	}
	return r
}

// new_file_reader returns a new `Reader` ready to read archive at `path`.
pub fn new_file_reader(path string, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_file(path, alloc)!
	return open(src, opts)!
}

// new_bytes_reader returns a new `Reader` ready to read archive bytes `b`.
// NOTE: `b` should outlive the returned `Reader`.
pub fn new_bytes_reader(b []u8, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_bytes(b, alloc)!
	return open(src, opts)!
}

// new_memory_reader returns a new `Reader` ready to read archive of `size` bytes at `p`.
// NOTE: `p` should outlive the returned `Reader`.
pub fn new_memory_reader(p &u8, size u64, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_memory(p, size, alloc)!
	return open(src, opts)!
}

// name_len returns how much of `n` bytes at `p` is a name.
//
// NOTE: It seems some archivers put comments behind a NUL in the name field...
fn name_len(p &u8, n int) int {
	len := n
	if len > c_max_name_size {
		len = c_max_name_size
	}
	for i in 0..len {
		if p[i] == u8(0) {
			return i
		}
	}
	return len
}

// set_name copies `n` bytes at `p` into the base name being built.
fn (r &Reader) set_name(p &u8, n int) {
	len :: name_len(p, n)
	if len > 0 {
		mem.memcpy(r.namebuf, p, isize(len))
	}
	r.namelen = len
}

// set_dir copies `n` bytes at `p` into the directory part being built.
fn (r &Reader) set_dir(p &u8, n int) {
	len :: name_len(p, n)
	if len > 0 {
		mem.memcpy(r.dirbuf, p, isize(len))
	}
	r.dirlen = len
}

// apply_ext applies extended header of `typ` with `n` bytes at `p` into `e`.
fn (r &Reader) apply_ext(typ u8, p &u8, n int, e &Entry) {
	if typ == c_ext_common {
		if n >= 2 {
			e.header_crc = binary.read_le_u16_ptr(p, 0)
			e.has_header_crc = true
		}
		return
	}
	if typ == c_ext_filename {
		r.set_name(p, n)
		return
	}
	if typ == c_ext_dirname {
		r.set_dir(p, n)
		return
	}
	if typ == c_ext_comment {
		if r.comment.str != nil {
			r.allocator.free(r.comment.str)
		}
		r.comment = str_from(p, n, r.allocator)
		return
	}
	if typ == c_ext_dos_attr {
		if n >= 2 {
			e.attribute = u8(binary.read_le_u16_ptr(p, 0))
		}
		return
	}
	if typ == c_ext_windows_time {
		if n >= 16 && e.header_level < u8(2) {
			e.mtime = time.unix_from_filetime(binary.read_le_u64_ptr(p, 8))
		}
		return
	}
	if typ == c_ext_size {
		if n >= 16 {
			e.compressed_size = binary.read_le_u64_ptr(p, 0)
			e.uncompressed_size = binary.read_le_u64_ptr(p, 8)
		}
		return
	}
	if typ == c_ext_unix_perm {
		if n >= 2 {
			e.unix_mode = binary.read_le_u16_ptr(p, 0)
		}
		return
	}
	if typ == c_ext_unix_gid_uid {
		if n >= 4 {
			e.unix_gid = binary.read_le_u16_ptr(p, 0)
			e.unix_uid = binary.read_le_u16_ptr(p, 2)
		}
		return
	}
	if typ == c_ext_unix_mtime {
		if n >= 4 {
			e.mtime = i64(binary.read_le_u32_ptr(p, 0))
		}
		return
	}
	// NOTE: group, user names, multi volume, authenticity, encapsulation, etc. is skipped for now
}

fn (r &Reader) read_ext_chain(at u64, size int, size_len int, e &Entry) !u64 {
	total :: r.src.size()
	whole := u64(0)
	pos := at
	next := size
	seen := 0
	for next != 0 {
		if next < size_len + 1 {
			return error('lha: extended ${next} bytes header is too short'@error, code: c_err_bad_format)
		}
		if next > c_max_header_size {
			return error('lha: extended ${next} bytes header larger than format limit'@error, code: c_err_bad_format)
		}
		if pos + u64(next) > total {
			return error('lha: extended ${next} bytes header, offset ${pos} overflow the end of the archive'@error, code: c_err_bad_format)
		}
		r.src.read_at(pos, r.ext, next)!
		r.apply_ext(r.ext[0], r.ext + 1, next - 1 - size_len, e)
		whole = whole + u64(next)
		pos = pos + u64(next)
		next = if size_len == 2 {
			int(binary.read_le_u16_ptr(r.ext, next - 2))
		} else {
			int(binary.read_le_u32_ptr(r.ext, next - 4))
		}
		seen++
		if seen > c_max_ext_headers {
			return error('lha: extended header does not seem to end', code: c_err_bad_format)
		}
	}
	return whole
}

fn (r &Reader) finish_entry(e &Entry) {
	e.name = path_join_from(r.dirbuf, r.dirlen, r.namebuf, r.namelen, r.allocator)
	e.comment = if r.comment.str != nil { r.comment } else { str_empty(r.allocator) }
	r.comment = str_nil()
	n :: int(e.name.len)
	e.is_dir = e.method == .lhd || (n > 0 && (&u8(e.name.str))[n - 1] == c_slash)
	if e.method == .lhd {
		e.uncompressed_size = u64(0)
	}
}

// read_headers reads every (member) header from the start of the archive to the end.
fn (r &Reader) read_headers() ! {
	total :: r.src.size()
	at := u64(0)
	for at + u64(c_common_header_size) <= total {
		peek := c_level3_base_size
		if at + u64(peek) > total {
			peek = int(total - at)
		}
		r.src.read_at(at, r.hdr, peek)!
		if r.hdr[0] == u8(0) {
			break
		}
		level :: int(r.hdr[20])
		if level > 3 {
			return error('lha: header level ${level} at offset ${at} is not supported'@error, code: c_err_bad_format)
		}
		r.namelen = 0
		r.dirlen = 0
		e := Entry{
			name:              str_nil()
			comment:           str_nil()
			method:            .unknown
			compressed_size:   u64(0)
			uncompressed_size: u64(0)
			data_offset:       u64(0)
			header_offset:     at
			crc:               u16(0)
			has_crc:           false
			header_crc:        u16(0)
			has_header_crc:    false
			mtime:             i64(0)
			dos_time:          u16(0)
			dos_date:          u16(0)
			attribute:         u8(0)
			header_level:      u8(level)
			os_id:             c_os_generic
			unix_mode:         u16(0)
			unix_uid:          u16(0)
			unix_gid:          u16(0)
			is_dir:            false
		}
		next_at := if level <= 1 {
			r.read_header_level01(at, level, &e)!
		} else if level == 2 {
			r.read_header_level2(at, &e)!
		} else {
			r.read_header_level3(at, &e)!
		}
		if e.data_offset + e.compressed_size > total {
			return error('lha: data entry at offset ${at} overflow the archive'@error, code: c_err_bad_format)
		}
		r.finish_entry(&e)
		r.entries << e
		if next_at <= at {
			return error('lha: header at offset ${at} does not advance the archive'@error, code: c_err_bad_format)
		}
		at = next_at

		if r.opts.on_progress != nil {
			ok :: r.opts.on_progress(Progress{
				op:          .scan
				entry_index: r.entries.len - 1
				entry_count: 0
				entry_name:  e.name
				entry_done:  u64(1)
				entry_total: u64(1)
				total_done:  at
				total_total: total
			}, r.opts.user_data)
			if !ok {
				return error('lha: cancelled while scanning the archive', code: c_err_cancelled)
			}
		}
	}
	return
}

fn (r &Reader) read_common(e &Entry) {
	e.method = method_from_id(r.hdr + 2)
	e.compressed_size = u64(binary.read_le_u32_ptr(r.hdr, 7))
	e.uncompressed_size = u64(binary.read_le_u32_ptr(r.hdr, 11))
	e.attribute = r.hdr[19]
}

fn (r &Reader) read_header_level01(at u64, level int, e &Entry) !u64 {
	total :: r.src.size()
	base :: int(r.hdr[0]) + 2
	if base < c_level0_min_size || at + u64(base) > total {
		return error('lha: level ${level} header at offset ${at} is truncated'@error, code: c_err_bad_format)
	}
	r.src.read_at(at, r.hdr, base)!
	sum :: header_checksum(r.hdr + 2, base - 2)
	if sum != r.hdr[1] {
		return error('lha: level ${level} header at offset ${at} failed checksum test (got ${sum}, expected ${r.hdr[1]})'@error, code: c_err_checksum)
	}
	r.read_common(e)
	e.dos_time = binary.read_le_u16_ptr(r.hdr, 15)
	e.dos_date = binary.read_le_u16_ptr(r.hdr, 17)
	e.mtime = dos.to_unix(e.dos_date, e.dos_time)

	nlen :: int(r.hdr[21])
	if c_level0_min_size + nlen > base {
		return error('lha: name of entry at offset ${at} overflow its header'@error, code: c_err_bad_format)
	}
	r.set_name(r.hdr + c_level0_min_size, nlen)
	rest := c_level0_min_size + nlen
	if rest + 2 <= base {
		e.crc = binary.read_le_u16_ptr(r.hdr, rest)
		e.has_crc = true
		rest = rest + 2
		if rest < base {
			e.os_id = r.hdr[rest]
			rest++
		}
	}

	if level == 0 {
		// The area after OS id is OS specific. LHa's UNIX flavour puts `time_t` and mode, uid and gid there...
		if e.os_id == c_os_unix && rest + 11 <= base {
			e.mtime = i64(binary.read_le_u32_ptr(r.hdr, rest + 1))
			e.unix_mode = binary.read_le_u16_ptr(r.hdr, rest + 5)
			e.unix_uid = binary.read_le_u16_ptr(r.hdr, rest + 7)
			e.unix_gid = binary.read_le_u16_ptr(r.hdr, rest + 9)
		}
		e.data_offset = at + u64(base)
		return e.data_offset + e.compressed_size
	}

	first :: int(binary.read_le_u16_ptr(r.hdr, base - 2))
	ext_total :: r.read_ext_chain(at + u64(base), first, 2, e)!
	skip :: e.compressed_size
	if ext_total > skip {
		return error('lha: extended headers of entry at offset ${at} is larger than the data'@error, code: c_err_bad_format)
	}
	e.compressed_size = skip - ext_total
	e.data_offset = at + u64(base) + ext_total
	return e.data_offset + e.compressed_size
}

fn (r &Reader) read_header_level2(at u64, e &Entry) !u64 {
	total :: r.src.size()
	hsize :: int(binary.read_le_u16_ptr(r.hdr, 0))
	if hsize < c_level2_base_size || at + u64(hsize) > total {
		return error('lha: level 2 header at offset ${at} is truncated'@error, code: c_err_bad_format)
	}
	r.read_common(e)
	e.mtime = i64(binary.read_le_u32_ptr(r.hdr, 15))
	e.dos_date = dos.date_from_unix(e.mtime)
	e.dos_time = dos.time_from_unix(e.mtime)
	e.crc = binary.read_le_u16_ptr(r.hdr, 21)
	e.has_crc = true
	e.os_id = r.hdr[23]
	first :: int(binary.read_le_u16_ptr(r.hdr, c_level2_first_ext))
	r.read_ext_chain(at + u64(c_level2_first_ext + 2), first, 2, e)!
	e.data_offset = at + u64(hsize)
	return e.data_offset + e.compressed_size
}

fn (r &Reader) read_header_level3(at u64, e &Entry) !u64 {
	total :: r.src.size()
	if at + u64(c_level3_base_size) > total {
		return error('lha: level 3 header at offset ${at} is truncated'@error, code: c_err_bad_format)
	}
	if int(binary.read_le_u16_ptr(r.hdr, 0)) != c_level3_word_size {
		return error('lha: level 3 header at offset ${at} has unsupprted size field'@error, code: c_err_unsupported)
	}
	hsize :: binary.read_le_u32_ptr(r.hdr, 24)
	if u64(hsize) < u64(c_level3_base_size) || at + u64(hsize) > total {
		return error('lha: level 3 header at offset ${at} is truncated'@error, code: c_err_bad_format)
	}
	r.read_common(e)
	e.mtime = i64(binary.read_le_u32_ptr(r.hdr, 15))
	e.dos_date = dos.date_from_unix(e.mtime)
	e.dos_time = dos.time_from_unix(e.mtime)
	e.crc = binary.read_le_u16_ptr(r.hdr, 21)
	e.has_crc = true
	e.os_id = r.hdr[23]
	first :: int(binary.read_le_u32_ptr(r.hdr, c_level3_first_ext))
	r.read_ext_chain(at + u64(c_level3_first_ext + 4), first, 4, e)!
	e.data_offset = at + u64(hsize)
	return e.data_offset + e.compressed_size
}

// len returns the number of entries in the archive.
pub fn (r &Reader) len() int {
	return r.entries.len
}

// entry returns the entry at `i`.
pub fn (r &Reader) entry(i int) !Entry {
	if i < 0 || i >= r.entries.len {
		return error('lha: entry index ${i} out of range (${r.entries.len} entries)'@error)
	}
	return r.entries[i]
}

// index_of returns the index of the entry named `name`, or `-1` if there is none.
pub fn (r &Reader) index_of(name string) int {
	for i in 0..r.entries.len {
		if r.entries[i].name == name {
			return i
		}
	}
	return -1
}

// find returns the entry named `name`, or `none`.
pub fn (r &Reader) find(name string) ?Entry {
	i :: r.index_of(name)
	if i < 0 {
		return none
	}
	return r.entries[i]
}

// total_uncompressed returns the sum of every entry's *uncompressed* size.
pub fn (r &Reader) total_uncompressed() u64 {
	n := u64(0)
	for i in 0..r.entries.len {
		n = n + r.entries[i].uncompressed_size
	}
	return n
}

// free free up all resources used by `r`, including `r` itself
pub fn (r &Reader) free() {
	a :: r.allocator
	for i in 0..r.entries.len {
		e :: r.entries[i]
		if e.name.str != nil {
			a.free(e.name.str)
		}
		if e.comment.str != nil {
			a.free(e.comment.str)
		}
	}
	r.entries.free()
	if r.comment.str != nil {
		a.free(r.comment.str)
		r.comment = str_nil()
	}
	if r.hdr != nil {
		a.free(r.hdr)
		r.hdr = nil
	}
	if r.ext != nil {
		a.free(r.ext)
		r.ext = nil
	}
	if r.namebuf != nil {
		a.free(r.namebuf)
		r.namebuf = nil
	}
	if r.dirbuf != nil {
		a.free(r.dirbuf)
		r.dirbuf = nil
	}
	if r.dec != nil {
		r.dec.free()
		r.dec = nil
	}
	if r.src != nil {
		r.src.free()
		r.src = nil
	}
	a.free(r)
}
