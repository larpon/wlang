// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

c_max_chunk_size_digits :: 15 // hex digits of a chunk size

pub enum ChunkedState {
	size
	extension
	size_lf
	data // chunk data
	data_cr // CR after the chunk data
	data_lf // LF after the chunk data
	trailer_start
	trailer
	trailer_lf
	final_lf
	done
	failed
}

pub struct ChunkedScanner {
	state       ChunkedState
	left        u64 // bytes left of current chunk
	size_digits int
}

// reset resets `cs`.
pub fn (cs &ChunkedScanner) reset() {
	cs.state = .size
	cs.left = u64(0)
	cs.size_digits = 0
}

// is_done returns `true` if `cs` is done.
pub fn (cs &ChunkedScanner) is_done() bool {
	return cs.state == .done
}

// has_failed returns `true` if `cs` is in `.failed` state.
pub fn (cs &ChunkedScanner) has_failed() bool {
	return cs.state == .failed
}

// feed feeds `n` bytes at `p` to `cs` and returns how many was handled.
// feed only returns less than `n` if state is at end or is malformed.
// See also: `is_done`
// See also: `has_failed`
pub fn (cs &ChunkedScanner) feed(p &u8, n int) int {
	i := 0
	for i < n {
		if cs.state == .done || cs.state == .failed {
			return i
		}
		ch :: p[i]
		match cs.state {
			.size {
				digit :: hex_val(ch)
				if digit >= 0 {
					if cs.size_digits >= c_max_chunk_size_digits {
						cs.state = .failed
						return i
					}
					cs.left = cs.left * u64(16) + u64(digit)
					cs.size_digits++
				} else if cs.size_digits == 0 {
					cs.state = .failed
					return i
				} else if ch == u8(13) {
					cs.state = .size_lf
				} else if ch == u8(`;`) || ch == u8(` `) || ch == u8(9) {
					cs.state = .extension
				} else {
					cs.state = .failed
					return i
				}
			}
			.extension {
				if ch == u8(13) {
					cs.state = .size_lf
				} else if ch == u8(10) {
					cs.state = .failed
					return i
				}
			}
			.size_lf {
				if ch != u8(10) {
					cs.state = .failed
					return i
				}
				cs.size_digits = 0
				if cs.left == u64(0) {
					cs.state = .trailer_start
				} else {
					cs.state = .data
				}
			}
			.data {
				avail :: u64(n - i)
				span :: if avail < cs.left { avail } else { cs.left }
				cs.left = cs.left - span
				i = i + int(span)
				if cs.left == u64(0) {
					cs.state = .data_cr
				}
				continue
			}
			.data_cr {
				if ch != u8(13) {
					cs.state = .failed
					return i
				}
				cs.state = .data_lf
			}
			.data_lf {
				if ch != u8(10) {
					cs.state = .failed
					return i
				}
				cs.state = .size
			}
			.trailer_start {
				if ch == u8(13) {
					cs.state = .final_lf
				} else if ch == u8(10) {
					cs.state = .failed
					return i
				} else {
					cs.state = .trailer
				}
			}
			.trailer {
				if ch == u8(13) {
					cs.state = .trailer_lf
				} else if ch == u8(10) {
					cs.state = .failed
					return i
				}
			}
			.trailer_lf {
				if ch != u8(10) {
					cs.state = .failed
					return i
				}
				cs.state = .trailer_start
			}
			.final_lf {
				if ch != u8(10) {
					cs.state = .failed
					return i
				}
				cs.state = .done
				return i + 1
			}
			.done {}
			.failed {}
		}
		i++
	}
	return i
}

// decode_chunked decodes chunked body at `n` bytes from `p`. decode_chunked returns length of the decoded data, or `-1`.
pub fn decode_chunked(p &u8, n int) int {
	cs := ChunkedScanner{}
	cs.feed(p, n)
	if !cs.is_done() {
		return -1
	}
	read := 0
	written := 0
	for {
		size := 0
		for hex_val(p[read]) >= 0 {
			size = size * 16 + hex_val(p[read])
			read++
		}
		for p[read] != u8(10) {
			read++
		}
		read++
		if size == 0 {
			return written
		}
		mem.memmove(p + written, p + read, isize(size))
		written += size
		read += size + 2
	}
	return written
}
