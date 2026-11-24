// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import encoding.binary
$import math.bits

c_key_stream_len :: 4 * block_size

pub struct CTR {
	cipher  Cipher
	counter Counter
}

// make_ctr returns `CTR` for 16, 24 or 32 byte `key`s with `iv` being first 16 byte counter block.
pub fn make_ctr(key []u8, iv []u8) !CTR {
	if iv.len != block_size {
		return error('aes: IV must be ${block_size} bytes, got ${iv.len}')
	}
	return CTR{
		cipher:  make_cipher(key)!
		counter: Counter{
			high: binary.read_be_u64(iv, 0)
			low:  binary.read_be_u64(iv, 8)
			used: c_key_stream_len
		}
	}
}

// xor_key_stream xors `src` with the next key stream bytes to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (ctr &CTR) xor_key_stream(src []u8, dst &[]u8) ! {
	if dst.len < src.len {
		return error('aes: CTR output must be at least ${src.len} bytes, got ${dst.len}')
	}
	ctr.counter.xor_key_stream(&ctr.cipher, src, dst)
}

// clear sets the round keys and key stream of `ctr` to all zeros.
pub fn (ctr &CTR) clear() {
	ctr.cipher.clear()
	ctr.counter.key_stream.clear()
}

struct Counter {
	high         u64
	low          u64
	is_counter32 bool // like GCM, only low 32 bits is incremented
	key_stream   State
	used         int
}

fn (k &Counter) xor_key_stream(c &Cipher, src []u8, dst &[]u8) {
	if dst.len < src.len {
		panic('aes: CTR output is shorter than input')
	}
	done := 0
	for done < src.len {
		if k.used == c_key_stream_len {
			k.make_key_stream(c)
		}
		if k.used == 0 && src.len - done >= c_key_stream_len {
			for i in 0..8 {
				binary.write_le_u64(dst, done + i * 8, binary.read_le_u64(src, done + i * 8) ^ k.key_stream.q[i])
			}
			k.used = c_key_stream_len
			done += c_key_stream_len
		} else {
			dst[done] = src[done] ^ u8(k.key_stream.q[k.used / 8] >> u64(8 * (k.used % 8)))
			k.used++
			done++
		}
	}
}

fn (k &Counter) make_key_stream(c &Cipher) {
	for i := 0; i < 8; i += 2 {
		k.key_stream.q[i] = bits.reverse_bytes_64(k.high)
		k.key_stream.q[i + 1] = bits.reverse_bytes_64(k.low)
		if k.is_counter32 {
			k.low = (k.low & 0xffffffff00000000) | u64(u32(k.low) + 1)
		} else {
			k.low++
			if k.low == 0 {
				k.high++
			}
		}
	}
	k.key_stream.words_to_bits()
	c.encrypt_state(&k.key_stream)
	k.key_stream.bits_to_words()
	k.used = 0
}
