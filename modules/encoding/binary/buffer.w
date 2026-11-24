// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

pub enum ByteOrder {
	little // least significant byte first
	big // most significant byte first
}

// Writer appends integers and bytes to `data`.
//
// ```w
// w := binary.Writer{data: []u8{@allocator: a}}
// at := w.begin_u32_prefix()
// w.write_string('abc')
// w.end_u32_prefix(at) // w.data is [3, 0, 0, 0, `a`, `b`, `c`]
// ```
pub struct Writer {
	data  []u8
	order ByteOrder
}

// write_u8 appends `v`.
pub fn (w &Writer) write_u8(v u8) {
	w.data << v
}

// write_u16 appends `v` in the byte order of `w`.
pub fn (w &Writer) write_u16(v u16) {
	w.write_uint(u64(v), 2)
}

// write_u32 appends `v` in the byte order of `w`.
pub fn (w &Writer) write_u32(v u32) {
	w.write_uint(u64(v), 4)
}

// write_u64 appends `v` in the byte order of `w`.
pub fn (w &Writer) write_u64(v u64) {
	w.write_uint(v, 8)
}

fn (w &Writer) write_uint(v u64, size int) {
	for i in 0..size {
		shift := if w.order == .big { 8 * (size - 1 - i) } else { 8 * i }
		w.data << u8(v >> u64(shift))
	}
}

// write_bytes appends `bytes`.
pub fn (w &Writer) write_bytes(bytes []u8) {
	for b in bytes {
		w.data << b
	}
}

// write_string appends the bytes of `s`.
pub fn (w &Writer) write_string(s string) {
	for i in 0..int(s.len) {
		w.data << s.at(i)
	}
}

// write_uleb128 appends `v` as unsigned LEB128, 7 bits per byte with the high bit set on all but the last byte.
pub fn (w &Writer) write_uleb128(v u64) {
	rest := v
	for {
		low := u8(rest & 0x7f)
		rest = rest >> 7
		if rest == 0 {
			w.data << low
			return
		}
		w.data << (low | 0x80)
	}
}

// write_sleb128 appends `v` as signed LEB128, like `write_uleb128` with the sign in bit 6 of the last byte.
pub fn (w &Writer) write_sleb128(v i64) {
	rest := v
	for {
		low := u8(rest & 0x7f)
		rest = rest >> 7
		if (rest == 0 && (low & 0x40) == 0) || (rest == -1 && (low & 0x40) != 0) {
			w.data << low
			return
		}
		w.data << (low | 0x80)
	}
}

// align appends zero bytes until the length of `data` is a multiple of `n`.
pub fn (w &Writer) align(n int) {
	for w.data.len % n != 0 {
		w.data << u8(0)
	}
}

// write_u32_prefixed appends the length of `bytes` as `u32` and then `bytes`.
pub fn (w &Writer) write_u32_prefixed(bytes []u8) {
	w.write_u32(u32(bytes.len))
	w.write_bytes(bytes)
}

// begin_u32_prefix appends a `u32` length prefix placeholder and returns its position for `end_u32_prefix`.
pub fn (w &Writer) begin_u32_prefix() int {
	position := w.data.len
	w.write_u32(0)
	return position
}

// end_u32_prefix ends the prefix by setting length at `position` to the number of bytes appended after.
pub fn (w &Writer) end_u32_prefix(position int) {
	length := u32(w.data.len - position - 4)
	if w.order == .big {
		write_be_u32(&w.data, position, length)
	} else {
		write_le_u32(&w.data, position, length)
	}
}

// Reader reads integers and bytes of `data` from `position` on.
// The reads return an error instead of reading past the end of `data`.
pub struct Reader {
	data     []u8
	position int
	order    ByteOrder
}

// is_empty returns `true` if all bytes of `r` are read.
pub fn (r &Reader) is_empty() bool {
	return r.position >= r.data.len
}

// remaining returns the number of bytes left to read.
pub fn (r &Reader) remaining() int {
	return if r.position < r.data.len { r.data.len - r.position } else { 0 }
}

// read_u8 returns the next byte.
pub fn (r &Reader) read_u8() !u8 {
	r.check(1)!
	v := r.data[r.position]
	r.position++
	return v
}

// read_u16 returns the next `u16` in the byte order of `r`.
pub fn (r &Reader) read_u16() !u16 {
	return u16(r.read_uint(2)!)
}

// read_u32 returns the next `u32` in the byte order of `r`.
pub fn (r &Reader) read_u32() !u32 {
	return u32(r.read_uint(4)!)
}

// read_u64 returns the next `u64` in the byte order of `r`.
pub fn (r &Reader) read_u64() !u64 {
	return r.read_uint(8)!
}

fn (r &Reader) read_uint(size int) !u64 {
	r.check(size)!
	v := u64(0)
	for i in 0..size {
		shift := if r.order == .big { 8 * (size - 1 - i) } else { 8 * i }
		v |= u64(r.data[r.position + i]) << u64(shift)
	}
	r.position += size
	return v
}

// read_bytes returns a view of the next `n` bytes.
pub fn (r &Reader) read_bytes(n int) ![]u8 {
	r.check(n)!
	view := r.data.slice_view(r.position, r.position + n)
	r.position += n
	return view
}

// read_u32_prefixed returns a view of the next bytes with a `u32` length prefix, see `Writer.write_u32_prefixed`.
pub fn (r &Reader) read_u32_prefixed() ![]u8 {
	length := r.read_u32()!
	if u64(length) > u64(r.remaining()) {
		return error('binary: a length prefix of ${length} bytes is past the end of the data'@error)
	}
	return r.read_bytes(int(length))
}

// read_uleb128 returns the next unsigned LEB128 value, see `Writer.write_uleb128`.
pub fn (r &Reader) read_uleb128() !u64 {
	v := u64(0)
	for shift := 0; shift < 64; shift += 7 {
		b := r.read_u8()!
		v |= u64(b & 0x7f) << u64(shift)
		if b & 0x80 == 0 {
			return v
		}
	}
	return error('binary: a LEB128 value at ${r.position} is longer than 64 bits'@error)
}

// read_sleb128 returns the next signed LEB128 value, see `Writer.write_sleb128`.
pub fn (r &Reader) read_sleb128() !i64 {
	v := i64(0)
	for shift := 0; shift < 64; shift += 7 {
		b := r.read_u8()!
		v |= i64(b & 0x7f) << i64(shift)
		if b & 0x80 == 0 {
			if shift + 7 < 64 && (b & 0x40) != 0 {
				v |= i64(-1) << i64(shift + 7)
			}
			return v
		}
	}
	return error('binary: a LEB128 value at ${r.position} is longer than 64 bits'@error)
}

// skip skips the next `n` bytes.
pub fn (r &Reader) skip(n int) ! {
	r.check(n)!
	r.position += n
}

fn (r &Reader) check(n int) ! {
	if n < 0 || n > r.remaining() {
		return error('binary: reading ${n} bytes at ${r.position} is past the end of the data'@error)
	}
}
