// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import encoding.binary
$import io

c_page_header_len :: 27 // fixed part of page header
c_page_body_max :: 255 * 255 // max body bytes of one page
c_page_fill :: 4096
c_scan_len :: 4096
c_flag_continued :: 1
c_flag_bos :: 2 // page header type bit of first page
c_flag_eos :: 4 // page header type bit of last page
c_crc_table :: $run make_crc_table()

// make_crc_table returns the CRC-32 table of polynomial `0x04c11db7` without reflection.
fn make_crc_table() [256]u32 {
	table := [256]u32{}
	for i in 0..256 {
		r := u32(i) << 24
		for _ in 0..8 {
			if r & u32(0x80000000) != 0 {
				r = (r << 1) ^ u32(0x04c11db7)
			} else {
				r = r << 1
			}
		}
		table[i] = r
	}
	return table
}

fn crc_update(crc u32, p &u8, n int) u32 {
	c := crc
	for i in 0..n {
		c = (c << 8) ^ c_crc_table[int(((c >> 24) ^ u32(p[i])) & 0xFF)]
	}
	return c
}

// is_capture returns `true` if the four bytes at `p` are `OggS`.
fn is_capture(p &u8) bool {
	return p[0] == 0x4F && p[1] == 0x67 && p[2] == 0x67 && p[3] == 0x53
}

// load_page loads the page at the read position into `d` and returns `1`.
// load_page returns `0` at end, or `-1` if there is no valid page.
fn (d &Decoder) load_page() int {
	start :: i64(d.r.tell())
	head := &d.page_head[0]
	if (d.r.read(head, c_page_header_len) or { 0 }) < c_page_header_len {
		return 0
	}
	if !is_capture(head) || head[4] != 0 {
		return -1
	}
	seg_count :: int(head[26])
	if (d.r.read(head + isize(c_page_header_len), seg_count) or { 0 }) < seg_count {
		return 0
	}
	body_len := 0
	for i in 0..seg_count {
		body_len += int(head[c_page_header_len + i])
	}
	if (d.r.read(d.page_body.data, body_len) or { 0 }) < body_len {
		return 0
	}
	stored :: binary.read_le_u32_ptr(head, 22)
	for i in 22..26 {
		head[i] = 0
	}
	crc :: crc_update(crc_update(u32(0), head, c_page_header_len + seg_count), d.page_body.data, body_len)
	if crc != stored {
		return -1
	}
	d.page_flags = int(head[5])
	d.page_granule = i64(binary.read_le_u64_ptr(head, 6))
	d.page_serial = binary.read_le_u32_ptr(head, 14)
	d.page_seg_count = seg_count
	d.page_off = start
	d.page_end = start + i64(c_page_header_len + seg_count + body_len)
	d.seg_index = 0
	d.body_pos = 0
	d.last_complete_seg = -1
	for i in 0..seg_count {
		if head[c_page_header_len + i] < 255 {
			d.last_complete_seg = i
		}
	}
	return 1
}

// sync_page syncs to the first valid page that starts in `from..limit`, loads it and returns its offset, or `-1`.
fn (d &Decoder) sync_page(from i64, limit i64) i64 {
	off := from
	for off < limit {
		d.r.seek(u64(off)) or { return -1 }
		n :: d.r.read(d.scan_buf.data, c_scan_len) or { 0 }
		if n < 4 {
			return -1
		}
		for i in 0..n - 3 {
			if is_capture(d.scan_buf.data + isize(i)) {
				at :: off + i64(i)
				if at >= limit {
					return -1
				}
				d.r.seek(u64(at)) or { return -1 }
				if d.load_page() == 1 {
					return at
				}
			}
		}
		off += i64(n - 3)
	}
	return -1
}

// next_page loads the next page of the stream and returns `false` at end.
fn (d &Decoder) next_page() bool {
	for {
		at :: i64(d.r.tell())
		status :: d.load_page()
		if status == 0 {
			return false
		}
		if status < 0 {
			size :: (if d.r.has_size() { i64(d.r.size()) } else { i64(-1) })
			if d.sync_page(at + 1, if size < 0 { i64(0x7FFFFFFFFFFFFFFF) } else { size }) < 0 {
				return false
			}
			d.r.seek(u64(d.page_end)) or { return false }
		}
		if d.page_serial == d.serial {
			return true
		}
	}
	return false
}

// next_packet reads the next complete packet into `d.packet` and returns `false` at end.
fn (d &Decoder) next_packet() bool {
	d.packet_len = 0
	d.in_packet = false
	for {
		if d.seg_index >= d.page_seg_count {
			if !d.next_page() {
				return false
			}
			is_continued :: d.page_flags & c_flag_continued != 0
			if is_continued && d.packet_len == 0 && !d.in_packet {
				d.drop_fragment = true
			} else if !is_continued && d.in_packet {
				// continuation of the packet was lost in space and/or time
				d.packet_len = 0
				d.in_packet = false
			}
			if d.at_stream_start {
				d.at_stream_start = false
				d.set_start_position()
			}
			continue
		}
		lacing :: int(d.page_head[c_page_header_len + d.seg_index])
		if !d.drop_fragment {
			if d.packet_len + lacing > d.packet.len {
				d.grow_packet(d.packet_len + lacing)
			}
			mem.memcpy(d.packet.data + isize(d.packet_len), d.page_body.data + isize(d.body_pos), isize(lacing))
			d.packet_len += lacing
		}
		d.body_pos += lacing
		d.seg_index++
		if lacing == 255 {
			d.in_packet = !d.drop_fragment
			continue
		}
		d.in_packet = false
		if d.drop_fragment {
			d.drop_fragment = false
			continue
		}
		is_last :: d.seg_index - 1 == d.last_complete_seg
		d.packet_granule = if is_last { d.page_granule } else { i64(-1) }
		d.packet_eos = is_last && d.page_flags & c_flag_eos != 0
		return true
	}
	return false
}

fn (d &Decoder) grow_packet(size int) {
	bigger := []u8{len: size * 2, @allocator: d.arena.allocator()}
	mem.memcpy(bigger.data, d.packet.data, isize(d.packet_len))
	d.packet = bigger
}

struct PageWriter {
	serial       u32
	sequence     u32
	segs         [255]u8
	seg_count    int
	body         []u8
	granule      i64 = -1
	is_continued bool
	is_first     bool = true
}

// add_packet adds the `len` bytes at `data` as one packet ending at `granule` and writes the full pages to `w`.
fn (pw &PageWriter) add_packet(w &io.Writer, data &u8, len int, granule i64, eos bool) ! {
	pos := 0
	for {
		if pw.seg_count == 255 {
			pw.flush(w, false)!
			pw.is_continued = true
		}
		lacing :: if len - pos < 255 { len - pos } else { 255 }
		pw.segs[pw.seg_count] = u8(lacing)
		pw.seg_count++
		for i in 0..lacing {
			pw.body << data[pos + i]
		}
		pos += lacing
		if lacing < 255 {
			break
		}
	}
	pw.granule = granule
	if eos || pw.body.len >= c_page_fill {
		pw.flush(w, eos)!
	}
}

fn (pw &PageWriter) flush(w &io.Writer, eos bool) ! {
	if pw.seg_count == 0 && !eos {
		return
	}
	head := [282]u8{}
	head[0] = 0x4F
	head[1] = 0x67
	head[2] = 0x67
	head[3] = 0x53
	flags := 0
	if pw.is_continued {
		flags |= c_flag_continued
	}
	if pw.is_first {
		flags |= c_flag_bos
	}
	if eos {
		flags |= c_flag_eos
	}
	head[5] = u8(flags)
	binary.write_le_u64_ptr(&head[0], 6, u64(pw.granule))
	binary.write_le_u32_ptr(&head[0], 14, pw.serial)
	binary.write_le_u32_ptr(&head[0], 18, pw.sequence)
	head[26] = u8(pw.seg_count)
	for i in 0..pw.seg_count {
		head[c_page_header_len + i] = pw.segs[i]
	}
	head_len :: c_page_header_len + pw.seg_count
	crc :: crc_update(crc_update(u32(0), &head[0], head_len), pw.body.data, pw.body.len)
	binary.write_le_u32_ptr(&head[0], 22, crc)
	w.write(&head[0], head_len)!
	w.write(pw.body.data, pw.body.len)!
	pw.sequence++
	pw.seg_count = 0
	pw.body.clear()
	pw.granule = -1
	pw.is_continued = false
	pw.is_first = false
}
