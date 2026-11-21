// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import io

$import mem

c_cd_scratch_min :: 1024

c_cd_scratch_max :: 3 * 65535 + 16

// Entry represents one file (or directory) recorded in an archive's central directory.
pub struct Entry {
	name              string // path as stored, always with `/` separators
	comment           string // entry comment, usually empty
	method            u16 // compression method, see `Method` / `method_name`
	flags             u16 // general bit flags
	crc32             u32 // CRC-32 of the uncompressed data
	compressed_size   u64
	uncompressed_size u64
	local_offset      u64 // offset of the local file header
	dos_time          u16
	dos_date          u16
	internal_attrs    u16
	external_attrs    u32
	version_made_by   u16
	version_needed    u16
	disk_start        u32
	is_dir            bool
	is_utf8           bool
	is_encrypted      bool
	is_zip64          bool
}

// unix_mode returns the UNIX permission bits recorded for the entry, or `0` if the archive was not produced on a UNIX-like host.
pub fn (e &Entry) unix_mode() u32 {
	if (e.version_made_by >> u16(8)) != u16(3) {
		return u32(0)
	}
	return e.external_attrs >> c_unix_mode_shift
}

// method_name returns a readable name for the entry's compression method.
pub fn (e &Entry) method_name() string {
	return method_name(e.method)
}

pub struct Reader {
	src        &io.Reader
	entries    []Entry
	comment    string
	cd_offset  u64 // central directory offset
	cd_size    u64
	eocd_at    u64 // offset of the end-of-central directory record
	zip64      bool // archive uses ZIP64 end-of-central directory records
	prepended  u64 // bytes of non-archive data before the archive (self extracting)
	scratch    &u8 // reusable buffer
	scratchcap int
	inf        &Inflater
	opts       Options
	allocator  mem.Allocator
}

fn (r &Reader) read_eocd() ! {
	total :: r.src.size()
	if total < u64(c_eocd_size) {
		return error('zip: not a zip archive, it is only ${total} bytes long'@error)
	}
	want := u64(c_eocd_search_size)
	if want > total {
		want = total
	}
	start :: total - want
	buf := &u8(r.allocator.alloc(want))
	if buf == nil {
		return error('zip: cannot allocate ${want} bytes to search for the end-of-central directory'@error)
	}
	defer {
		r.allocator.free(buf)
	}
	r.src.read_at(start, buf, int(want))!

	found := -1
	i := int(want) - c_eocd_size
	for i >= 0 {
		if binary.read_le_u32_ptr(buf, i) == c_sig_eocd {
			clen :: int(binary.read_le_u16_ptr(buf, i + 20))
			if i + c_eocd_size + clen == int(want) {
				found = i
				break
			}
		}
		i--
	}
	if found < 0 {
		return error('zip: end-of-central directory record not found, this is not a zip archive (or it is truncated)')
	}
	eocd_at :: start + u64(found)
	r.eocd_at = eocd_at

	disk :: binary.read_le_u16_ptr(buf, found + 4)
	cd_disk :: binary.read_le_u16_ptr(buf, found + 6)
	mut_count := u64(binary.read_le_u16_ptr(buf, found + 10))
	mut_size := u64(binary.read_le_u32_ptr(buf, found + 12))
	mut_offset := u64(binary.read_le_u32_ptr(buf, found + 16))
	clen :: int(binary.read_le_u16_ptr(buf, found + 20))
	if clen > 0 {
		r.comment = str_from(buf + (found + c_eocd_size), clen, r.allocator)
	} else {
		r.comment = str_empty(r.allocator)
	}

	trailer_at := eocd_at

	// A ZIP64 locator sits immediately before the EOCD if the archive needs 64 bit values
	if eocd_at >= u64(c_zip64_locator_size) {
		loc_at :: eocd_at - u64(c_zip64_locator_size)
		if loc_at >= start {
			lo :: int(loc_at - start)
			if binary.read_le_u32_ptr(buf, lo) == c_sig_zip64_locator {
				z64_at :: binary.read_le_u64_ptr(buf, lo + 8)
				if z64_at + u64(c_zip64_eocd_size) <= total {
					z := &u8(r.allocator.alloc(u64(c_zip64_eocd_size)))
					if z == nil {
						return error('zip: cannot allocate the ZIP64 end-of-central directory record')
					}
					r.src.read_at(z64_at, z, c_zip64_eocd_size) or {
						r.allocator.free(z)
						return err
					}
					if binary.read_le_u32_ptr(z, 0) == c_sig_zip64_eocd {
						mut_count = binary.read_le_u64_ptr(z, 32)
						mut_size = binary.read_le_u64_ptr(z, 40)
						mut_offset = binary.read_le_u64_ptr(z, 48)
						r.zip64 = true
						trailer_at = z64_at
					}
					r.allocator.free(z)
				}
			}
		}
	}

	if !r.zip64 && (disk != u16(0) || cd_disk != u16(0)) {
		return error('zip: multi disk archives are not supported (disk ${disk}, directory on disk ${cd_disk})'@error)
	}
	if mut_size > total {
		return error('zip: the central directory claims ${mut_size} bytes but the archive is only ${total} bytes'@error)
	}

	// Self extracting archives prepend a stub that shift everything relative to the offsets in the headers.
	if mut_size > trailer_at {
		return error('zip: the central directory is larger than the space before the trailer')
	}
	real_cd :: trailer_at - mut_size
	r.prepended = u64(0)
	if real_cd >= mut_offset {
		r.prepended = real_cd - mut_offset
	}
	r.cd_offset = mut_offset + r.prepended
	r.cd_size = mut_size
	if r.cd_offset + r.cd_size > total {
		return error('zip: the central directory runs past the end of the archive')
	}
	if mut_count > u64(0x7FFFFFFF) {
		return error('zip: ${mut_count} entries is more than this build can address'@error)
	}
	r.entries = []Entry{cap: int(mut_count), @allocator: r.allocator}
}

fn (r &Reader) ensure_scratch(n int) !&u8 {
	if n <= r.scratchcap && r.scratch != nil {
		return r.scratch
	}
	ncap := if r.scratchcap > 0 { r.scratchcap } else { c_cd_scratch_min }
	for ncap < n {
		ncap = ncap * 2
	}
	if r.scratch != nil {
		r.allocator.free(r.scratch)
		r.scratch = nil
	}
	p :: &u8(r.allocator.alloc(u64(ncap)))
	if p == nil {
		return error('zip: cannot allocate a ${ncap} byte header buffer'@error)
	}
	r.scratch = p
	r.scratchcap = ncap
	return p
}

// parse_zip64_extra widens `e`'s sizes and offset from a ZIP64 extended information extra field.
//
// Per APPNOTE 4.5.3 the field only have members whose 32 bit counterpart is saturated, in a fixed order.
// Which members are present depends on the header just read...
fn parse_zip64_extra(p &u8, n int, need_usize bool, need_csize bool, need_off bool, need_disk bool, e &Entry) bool {
	at := 0
	for at + c_extra_header_size <= n {
		id :: binary.read_le_u16_ptr(p, at)
		size :: int(binary.read_le_u16_ptr(p, at + 2))
		body :: at + c_extra_header_size
		if body + size > n {
			return false
		}
		if id == c_extra_zip64 {
			o := body
			if need_usize {
				if o + 8 > body + size {
					return false
				}
				e.uncompressed_size = binary.read_le_u64_ptr(p, o)
				o = o + 8
			}
			if need_csize {
				if o + 8 > body + size {
					return false
				}
				e.compressed_size = binary.read_le_u64_ptr(p, o)
				o = o + 8
			}
			if need_off {
				if o + 8 > body + size {
					return false
				}
				e.local_offset = binary.read_le_u64_ptr(p, o)
				o = o + 8
			}
			if need_disk {
				if o + 4 > body + size {
					return false
				}
				e.disk_start = binary.read_le_u32_ptr(p, o)
			}
			return true
		}
		at = body + size
	}
	return false
}

fn (r &Reader) read_central() ! {
	at := r.cd_offset
	end :: r.cd_offset + r.cd_size
	fixed := &u8(r.allocator.alloc(u64(c_central_header_size)))
	if fixed == nil {
		return error('zip: cannot allocate a central directory header buffer')
	}
	defer {
		r.allocator.free(fixed)
	}
	index := 0
	for at + u64(c_central_header_size) <= end {
		r.src.read_at(at, fixed, c_central_header_size)!
		if binary.read_le_u32_ptr(fixed, 0) != c_sig_central {
			return error('zip: bad central directory signature for entry ${index} at offset ${at}'@error)
		}
		nlen :: int(binary.read_le_u16_ptr(fixed, 28))
		xlen :: int(binary.read_le_u16_ptr(fixed, 30))
		clen :: int(binary.read_le_u16_ptr(fixed, 32))
		varlen :: nlen + xlen + clen
		if at + u64(c_central_header_size + varlen) > end {
			return error('zip: central directory entry ${index} runs past the end of the directory'@error)
		}
		if varlen > c_cd_scratch_max {
			return error('zip: central directory entry ${index} has an impossible header length (${varlen})'@error)
		}
		vbuf := r.scratch
		if varlen > 0 {
			vbuf = r.ensure_scratch(varlen)!
			r.src.read_at(at + u64(c_central_header_size), vbuf, varlen)!
		}

		flags :: binary.read_le_u16_ptr(fixed, 8)
		usize32 :: binary.read_le_u32_ptr(fixed, 24)
		csize32 :: binary.read_le_u32_ptr(fixed, 20)
		off32 :: binary.read_le_u32_ptr(fixed, 42)
		disk16 :: binary.read_le_u16_ptr(fixed, 34)
		attrs :: binary.read_le_u32_ptr(fixed, 38)
		name :: str_from(vbuf, nlen, r.allocator)
		comment :: if clen > 0 {
			str_from(vbuf + (nlen + xlen), clen, r.allocator)
		} else {
			str_empty(r.allocator)
		}

		e := Entry{
			name:              name
			comment:           comment
			method:            binary.read_le_u16_ptr(fixed, 10)
			flags:             flags
			crc32:             binary.read_le_u32_ptr(fixed, 16)
			compressed_size:   u64(csize32)
			uncompressed_size: u64(usize32)
			local_offset:      u64(off32)
			dos_time:          binary.read_le_u16_ptr(fixed, 12)
			dos_date:          binary.read_le_u16_ptr(fixed, 14)
			internal_attrs:    binary.read_le_u16_ptr(fixed, 36)
			external_attrs:    attrs
			version_made_by:   binary.read_le_u16_ptr(fixed, 4)
			version_needed:    binary.read_le_u16_ptr(fixed, 6)
			disk_start:        u32(disk16)
			is_dir:            false
			is_utf8:           (flags & c_flag_utf8) != u16(0)
			is_encrypted:      (flags & (c_flag_encrypted | c_flag_strong_encryption)) != u16(0)
			is_zip64:          false
		}

		need_usize :: usize32 == c_u32_max
		need_csize :: csize32 == c_u32_max
		need_off :: off32 == c_u32_max
		need_disk :: disk16 == c_u16_max
		if need_usize || need_csize || need_off || need_disk {
			if xlen > 0 {
				e.is_zip64 = parse_zip64_extra(vbuf + nlen, xlen, need_usize, need_csize, need_off, need_disk, &e)
			}
			if !e.is_zip64 {
				return error('zip: entry "${e.name}" needs a ZIP64 extended information extra field but does not have a usable one'@error)
			}
		}
		e.local_offset = e.local_offset + r.prepended
		e.is_dir = (nlen > 0 && vbuf[nlen - 1] == u8(`/`)) || (attrs & c_dos_attr_directory) != u32(0)

		r.entries << e
		at = at + u64(c_central_header_size + varlen)
		index++

		if r.opts.on_progress != nil {
			ok :: r.opts.on_progress(Progress{
				op:          .scan
				entry_index: index - 1
				entry_count: r.entries.cap
				entry_name:  e.name
				entry_done:  u64(1)
				entry_total: u64(1)
				total_done:  at - r.cd_offset
				total_total: r.cd_size
			}, r.opts.user_data)
			if !ok {
				return error('zip: cancelled while reading the central directory', code: c_err_cancelled)
			}
		}
	}
	return
}

fn open(src &io.Reader, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	r := &Reader{
		src:        src
		entries:    []Entry{@allocator: alloc}
		comment:    str_nil()
		cd_offset:  u64(0)
		cd_size:    u64(0)
		zip64:      false
		prepended:  u64(0)
		scratch:    nil
		scratchcap: 0
		inf:        nil
		opts:       opts
		allocator:  alloc
		@allocator: alloc
	}
	r.read_eocd() or {
		r.free()
		return err
	}
	r.read_central() or {
		r.free()
		return err
	}
	return r
}

// new_file_reader opens archive `path` for reading.
pub fn new_file_reader(path string, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_file(path, alloc)!
	return open(src, opts)!
}

// new_bytes_reader opens archive `p` of `size` bytes for reading.
// NOTE: `b` should outlive the returned `Reader`.
pub fn new_bytes_reader(b []u8, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_bytes(b, alloc)!
	return open(src, opts)!
}

// new_memory_reader opens archive `p` of `size` bytes for reading.
// NOTE: `b` should outlive the returned `Reader`.
pub fn new_memory_reader(p &u8, size u64, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	src :: io.new_reader_from_memory(p, size, alloc)!
	return open(src, opts)!
}

// len returns the number of entries in the archive.
pub fn (r &Reader) len() int {
	return r.entries.len
}

// entry returns the entry at `i`.
pub fn (r &Reader) entry(i int) !Entry {
	if i < 0 || i >= r.entries.len {
		return error('zip: entry index ${i} is out of range (${r.entries.len} entries)'@error)
	}
	return r.entries[i]
}

// index_of returns the index of the entry named `name`, or `-1` if there is none.
// Comparison is exact and case sensitive (like format specifies).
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

// entry_data_offset returns the offset of the (compressed) data of entry `i` in the archive.
pub fn (r &Reader) entry_data_offset(i int) !u64 {
	e :: r.entry(i)!
	return r.data_offset(e)!
}

// comment returns the archive level comment (empty if none exists).
pub fn (r &Reader) archive_comment() string {
	return r.comment
}

pub struct CentralDirectory {
	offset     u64
	size       u64
	end_offset u64 // eocd offset after any ZIP64 records
}

// central_directory returns info about the central directory of the archive.
pub fn (r &Reader) central_directory() CentralDirectory {
	return CentralDirectory{
		offset:     r.cd_offset
		size:       r.cd_size
		end_offset: r.eocd_at
	}
}

// is_zip64 reports whether the archive uses ZIP64 end-of-central-directory records.
pub fn (r &Reader) is_zip64() bool {
	return r.zip64
}

// total_uncompressed returns the sum of every entry's *uncompressed* size.
pub fn (r &Reader) total_uncompressed() u64 {
	n := u64(0)
	for i in 0..r.entries.len {
		n = n + r.entries[i].uncompressed_size
	}
	return n
}

// free releases the reader, all strings it owns and the underlying source.
pub fn (r &Reader) free() {
	for i in 0..r.entries.len {
		e :: r.entries[i]
		if e.name.str != nil {
			r.allocator.free(e.name.str)
		}
		if e.comment.str != nil {
			r.allocator.free(e.comment.str)
		}
	}
	r.entries.free()
	if r.comment.str != nil {
		r.allocator.free(r.comment.str)
	}
	r.comment = str_nil()
	if r.scratch != nil {
		r.allocator.free(r.scratch)
		r.scratch = nil
	}
	if r.inf != nil {
		r.inf.free()
		r.inf = nil
	}
	if r.src != nil {
		r.src.free()
		r.src = nil
	}
	r.allocator.free(r)
}
