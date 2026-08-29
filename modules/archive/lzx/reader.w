// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import encoding.binary
$import io

$import mem
$import hash.crc

// Entry represents one member of an archive.
pub struct Entry {
	name              string // path as stored, always with `/` separators
	comment           string
	method            Method
	uncompressed_size u64
	compressed_size   u64 // `0` unless it ends a group
	data_offset       u64 // where stream starts
	header_offset     u64
	crc               u32 // CRC-32 of uncompressed data
	header_crc        u32
	mtime             i64 // UNIX modification time (UTC)
	attributes        u8
	is_merged         bool
	group             int
	group_index       int
	group_offset      u64
}

// method_name returns a string name for the entry's compression method.
pub fn (e &Entry) method_name() string {
	return e.method.name()
}

// is_readable returns `true` if this module can unpack the entry.
pub fn (e &Entry) is_readable() bool {
	return e.method.is_readable()
}

// is_dir returns `true` if the entry is a directory.
//
// LZX does not seem to use directory type members - but seem to use a trailing separator?
pub fn (e &Entry) is_dir() bool {
	n :: int(e.name.len)
	return n > 0 && (&u8(e.name.str))[n - 1] == c_slash
}

pub struct Reader {
	src       &io.Reader
	entries   []Entry
	hdr       &u8
	dec       &Decoder

	cur_group int
	cur_at    u64
	opts      Options
	allocator mem.Allocator
}

fn open(src &io.Reader, opts Options) !&Reader {
	alloc :: __pick_allocator(opts.allocator, context.@allocator)
	hdr := &u8(alloc.alloc(u64(c_entry_header_size + 2 * (c_max_name_size + 1))))
	r := &Reader{
		src:        src
		entries:    []Entry{@allocator: alloc}
		hdr:        hdr
		dec:        nil
		cur_group:  -1
		cur_at:     u64(0)
		opts:       opts
		allocator:  alloc
		@allocator: alloc
	}
	if hdr == nil {
		r.free()
		return error('lzx: can not allocate header buffer', code: c_err_io)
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

// read_headers reads every (member) header from the start of the archive to the end.
fn (r &Reader) read_headers() ! {
	total :: r.src.size()
	if total < u64(c_info_header_size) {
		return error('lzx: not an lzx archive, it is only ${total} bytes long'@error, code: c_err_bad_format)
	}
	r.src.read_at(u64(0), r.hdr, c_info_header_size)!
	if r.hdr[0] != c_magic_l || r.hdr[1] != c_magic_z || r.hdr[2] != c_magic_x {
		return error('lzx: not an lzx archive, it does not start with "LZX"', code: c_err_bad_format)
	}

	at := u64(c_info_header_size)
	group := 0
	// Members of a group are held back until the one that has the stream turns up
	group_first := 0
	group_bytes := u64(0)
	for at + u64(c_entry_header_size) <= total {
		p :: r.hdr
		r.src.read_at(at, p, c_entry_header_size)!
		nlen :: int(p[30])
		clen :: int(p[14])
		var_at :: at + u64(c_entry_header_size)
		if var_at + u64(nlen + clen) > total {
			return error('lzx: header at offset ${at} run past the end of the archive'@error, code: c_err_bad_format)
		}
		if nlen + clen > 0 {
			r.src.read_at(var_at, p + c_entry_header_size, nlen + clen)!
		}

		stored_crc :: binary.read_le_u32_ptr(p, 26)
		if r.opts.verify_names {
			// The header carries a CRC-32 of itself, computed with that field zeroed
			for k in 26..30 {
				p[k] = u8(0)
			}
			acc := crc.crc32_update(crc.crc32_begin(), p, c_entry_header_size + nlen + clen)
			if crc.crc32_end(acc) != stored_crc {
				return error('lzx: header at offset ${at} fails its CRC-32 check'@error, code: c_err_checksum)
			}
		}

		unpacked :: u64(binary.read_le_u32_ptr(p, 2))
		packed :: u64(binary.read_le_u32_ptr(p, 6))
		method :: method_from_id(p[11])
		merged :: (p[12] & c_flag_merged) != u8(0)
		e := Entry{
			name:              path_from(p + c_entry_header_size, nlen, r.allocator)
			comment:           if clen > 0 {
				str_from(p + (c_entry_header_size + nlen), clen, r.allocator)
			} else {
				str_empty(r.allocator)
			}
			method:            method
			uncompressed_size: unpacked
			compressed_size:   packed
			data_offset:       var_at + u64(nlen + clen)
			header_offset:     at
			crc:               binary.read_le_u32_ptr(p, 22)
			header_crc:        stored_crc
			mtime:             unix_from_lzx_date(binary.read_be_u32_ptr(p, 18))
			attributes:        p[0]
			is_merged:         merged
			group:             group
			group_index:       r.entries.len - group_first
			group_offset:      group_bytes
		}
		at = e.data_offset
		group_bytes = group_bytes + unpacked
		r.entries << e

		if packed > u64(0) {
			// This header carries the stream, so it closes the group
			if at + packed > total {
				return error('lzx: data of "${e.name}" run past end of the archive'@error, code: c_err_bad_format)
			}
			for k in group_first..r.entries.len {
				r.entries[k].data_offset = at
				r.entries[k].compressed_size = packed
				r.entries[k].method = method
			}
			at = at + packed
			group++
			group_first = r.entries.len
			group_bytes = u64(0)
		}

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
				return error('lzx: cancelled while scanning archive', code: c_err_cancelled)
			}
		}
	}
	if group_first != r.entries.len {
		return error('lzx: archive ends with ${r.entries.len - group_first} member(s) that could not be read'@error, code: c_err_bad_format)
	}
	return
}

// len returns the number of entries in the archive.
pub fn (r &Reader) len() int {
	return r.entries.len
}

// entry returns the entry at `i`.
pub fn (r &Reader) entry(i int) !Entry {
	if i < 0 || i >= r.entries.len {
		return error('lzx: entry index ${i} out of range (${r.entries.len} entries)'@error)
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
	if r.hdr != nil {
		a.free(r.hdr)
		r.hdr = nil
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
