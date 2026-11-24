// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

c_hasher_rate_max :: 168 // largest rate of all SHA3 and SHAKE variants

// Hasher is an allocation free running SHA3 hash, unlike `Digest`. Its zero value is a SHA3-256 `Hasher`.
pub struct Hasher {
	s          State
	buf        [c_hasher_rate_max]u8
	buffered   int
	rate       int = rate_256
	output_len int = size_256
}

// make_hasher224 returns a fresh SHA3-224 `Hasher`.
pub fn make_hasher224() Hasher {
	return Hasher{rate: rate_224, output_len: size_224}
}

// make_hasher256 returns a fresh SHA3-256 `Hasher`.
pub fn make_hasher256() Hasher {
	return Hasher{rate: rate_256, output_len: size_256}
}

// make_hasher384 returns a fresh SHA3-384 `Hasher`.
pub fn make_hasher384() Hasher {
	return Hasher{rate: rate_384, output_len: size_384}
}

// make_hasher512 returns a fresh SHA3-512 `Hasher`.
pub fn make_hasher512() Hasher {
	return Hasher{rate: rate_512, output_len: size_512}
}

// absorb absorbs `h.rate` bytes at `bytes` into the sponge.
fn (h &Hasher) absorb(bytes &u8) {
	for lane_index in 0..h.rate / 8 {
		lane := u64(0)
		for k in 0..8 {
			lane = lane | u64(bytes[lane_index * 8 + k]) << u64(8 * k)
		}
		h.s.a[lane_index % 5][lane_index / 5] ^= lane
	}
	h.s.kaccak_p_1600_24()
}

// write adds `data` to the hash.
pub fn (h &Hasher) write(data []u8) {
	bytes :: &u8(data.data)
	buf := &u8(&h.buf)
	i := 0
	if h.buffered > 0 {
		for i < data.len && h.buffered < h.rate {
			buf[h.buffered] = bytes[i]
			h.buffered++
			i++
		}
		if h.buffered < h.rate {
			return
		}
		h.absorb(buf)
		h.buffered = 0
	}
	for data.len - i >= h.rate {
		h.absorb(bytes + isize(i))
		i += h.rate
	}
	for i < data.len {
		buf[h.buffered] = bytes[i]
		h.buffered++
		i++
	}
}

// sum writes the digest to the first `h.size()` bytes of `out`.
pub fn (h &Hasher) sum(out &[]u8) ! {
	if out.len < h.output_len {
		return error('sha3: digest output must be at least ${h.output_len} bytes, got ${out.len}')
	}
	buf := &u8(&h.buf)
	for i in h.buffered..h.rate {
		buf[i] = u8(0)
	}
	buf[h.buffered] = buf[h.buffered] ^ u8(Padding.sha3)
	buf[h.rate - 1] = buf[h.rate - 1] ^ u8(0x80)
	h.absorb(buf)
	h.buffered = 0
	for i in 0..h.output_len {
		lane_index :: i / 8
		out[i] = u8((h.s.a[lane_index % 5][lane_index / 5] >> u64(8 * (i % 8))) & u64(0xFF))
	}
}

// size returns digest size in bytes.
pub fn (h &Hasher) size() int {
	return h.output_len
}

// block_size returns the HMAC block size in bytes.
pub fn (h &Hasher) block_size() int {
	return h.rate
}
