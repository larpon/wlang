// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `rc2` implements the RC2 block cipher (RFC 2268) with CBC mode and PKCS#5 padding.
//
// NOTE: RC2 is broken for security use. Use it for legacy formats only, like PKCS#12 files.
// The key table lookups are NOT constant time
//
// ```w
// data := rc2.cbc_encrypt(key, 40, iv, 'secret'.bytes())!
// plain := rc2.cbc_decrypt(key, 40, iv, data)!
// ```
$import mem

pub block_size :: 8

c_pi_table :: [256]u8{
	// PITABLE permutations of 0..255 from digits of PI
	0xd9, 0x78, 0xf9, 0xc4, 0x19, 0xdd, 0xb5, 0xed, 0x28, 0xe9, 0xfd, 0x79, 0x4a, 0xa0, 0xd8, 0x9d,
	0xc6, 0x7e, 0x37, 0x83, 0x2b, 0x76, 0x53, 0x8e, 0x62, 0x4c, 0x64, 0x88, 0x44, 0x8b, 0xfb, 0xa2,
	0x17, 0x9a, 0x59, 0xf5, 0x87, 0xb3, 0x4f, 0x13, 0x61, 0x45, 0x6d, 0x8d, 0x09, 0x81, 0x7d, 0x32,
	0xbd, 0x8f, 0x40, 0xeb, 0x86, 0xb7, 0x7b, 0x0b, 0xf0, 0x95, 0x21, 0x22, 0x5c, 0x6b, 0x4e, 0x82,
	0x54, 0xd6, 0x65, 0x93, 0xce, 0x60, 0xb2, 0x1c, 0x73, 0x56, 0xc0, 0x14, 0xa7, 0x8c, 0xf1, 0xdc,
	0x12, 0x75, 0xca, 0x1f, 0x3b, 0xbe, 0xe4, 0xd1, 0x42, 0x3d, 0xd4, 0x30, 0xa3, 0x3c, 0xb6, 0x26,
	0x6f, 0xbf, 0x0e, 0xda, 0x46, 0x69, 0x07, 0x57, 0x27, 0xf2, 0x1d, 0x9b, 0xbc, 0x94, 0x43, 0x03,
	0xf8, 0x11, 0xc7, 0xf6, 0x90, 0xef, 0x3e, 0xe7, 0x06, 0xc3, 0xd5, 0x2f, 0xc8, 0x66, 0x1e, 0xd7,
	0x08, 0xe8, 0xea, 0xde, 0x80, 0x52, 0xee, 0xf7, 0x84, 0xaa, 0x72, 0xac, 0x35, 0x4d, 0x6a, 0x2a,
	0x96, 0x1a, 0xd2, 0x71, 0x5a, 0x15, 0x49, 0x74, 0x4b, 0x9f, 0xd0, 0x5e, 0x04, 0x18, 0xa4, 0xec,
	0xc2, 0xe0, 0x41, 0x6e, 0x0f, 0x51, 0xcb, 0xcc, 0x24, 0x91, 0xaf, 0x50, 0xa1, 0xf4, 0x70, 0x39,
	0x99, 0x7c, 0x3a, 0x85, 0x23, 0xb8, 0xb4, 0x7a, 0xfc, 0x02, 0x36, 0x5b, 0x25, 0x55, 0x97, 0x31,
	0x2d, 0x5d, 0xfa, 0x98, 0xe3, 0x8a, 0x92, 0xae, 0x05, 0xdf, 0x29, 0x10, 0x67, 0x6c, 0xba, 0xc9,
	0xd3, 0x00, 0xe6, 0xcf, 0xe1, 0x9e, 0xa8, 0x2c, 0x63, 0x16, 0x01, 0x3f, 0x58, 0xe2, 0x89, 0xa9,
	0x0d, 0x38, 0x34, 0x1b, 0xab, 0x33, 0xff, 0xb0, 0xbb, 0x48, 0x0c, 0x5f, 0xb9, 0xb1, 0xcd, 0x2e,
	0xc5, 0xf3, 0xdb, 0x47, 0xe5, 0xa5, 0x9c, 0x77, 0x0a, 0xa6, 0x20, 0x68, 0xfe, 0x7f, 0xc1, 0xad,
}
c_rotations :: [4]u32{1, 2, 3, 5}

pub struct Cipher {
	keys [64]u32
}

// make_cipher returns `Cipher` for a 1 to 128 byte `key` with (between 1 to 1024) `effective_bits`.
pub fn make_cipher(key []u8, effective_bits int) !Cipher {
	if key.len < 1 || key.len > 128 {
		return error('rc2: key must be 1 to 128 bytes, got ${key.len}')
	}
	if effective_bits < 1 || effective_bits > 1024 {
		return error('rc2: effective key bits must be 1 to 1024, got ${effective_bits}')
	}
	expanded := [128]u8{}
	for i in 0..key.len {
		expanded[i] = key[i]
	}
	for i in key.len..128 {
		expanded[i] = c_pi_table[(int(expanded[i - 1]) + int(expanded[i - key.len])) & 0xff]
	}
	// reduce key to `effective_bits` bits
	effective_bytes :: (effective_bits + 7) / 8
	mask :: 0xff >> (8 * effective_bytes - effective_bits)
	expanded[128 - effective_bytes] = c_pi_table[int(expanded[128 - effective_bytes]) & mask]
	for i := 127 - effective_bytes; i >= 0; i-- {
		expanded[i] = c_pi_table[expanded[i + 1] ^ expanded[i + effective_bytes]]
	}
	c := Cipher{}
	for i in 0..64 {
		c.keys[i] = u32(expanded[2 * i]) | u32(expanded[2 * i + 1]) << 8
	}
	return c
}

// encrypt_block encrypts first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &Cipher) encrypt_block(src []u8, dst &[]u8) ! {
	check_block_lens(src, dst)!
	words := [4]u32{}
	for i in 0..4 {
		words[i] = u32(src[2 * i]) | u32(src[2 * i + 1]) << 8
	}
	// 5 mixing rounds, a mashing round, 6 mixing rounds, a mashing round and 5 mixing rounds
	key_index := 0
	for round in 0..16 {
		for i in 0..4 {
			sum :: words[i] + c.keys[key_index] + (words[(i + 3) % 4] & words[(i + 2) % 4]) + (~words[(i + 3) % 4] & words[(i + 1) % 4])
			key_index++
			shift :: c_rotations[i]
			words[i] = ((sum << shift) | ((sum & 0xffff) >> (16 - shift))) & 0xffff
		}
		if round == 4 || round == 10 {
			for i in 0..4 {
				words[i] = (words[i] + c.keys[words[(i + 3) % 4] & 63]) & 0xffff
			}
		}
	}
	for i in 0..4 {
		dst[2 * i] = u8(words[i] & 0xff)
		dst[2 * i + 1] = u8(words[i] >> 8)
	}
}

// decrypt_block decrypts the first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &Cipher) decrypt_block(src []u8, dst &[]u8) ! {
	check_block_lens(src, dst)!
	words := [4]u32{}
	for i in 0..4 {
		words[i] = u32(src[2 * i]) | u32(src[2 * i + 1]) << 8
	}
	key_index := 63
	for round := 15; round >= 0; round-- {
		for i := 3; i >= 0; i-- {
			shift :: c_rotations[i]
			rotated :: ((words[i] >> shift) | (words[i] << (16 - shift))) & 0xffff
			words[i] = (rotated - c.keys[key_index] - (words[(i + 3) % 4] & words[(i + 2) % 4]) - (~words[(i + 3) % 4] & words[(i + 1) % 4])) & 0xffff
			key_index--
		}
		if round == 5 || round == 11 {
			for i := 3; i >= 0; i-- {
				words[i] = (words[i] - c.keys[words[(i + 3) % 4] & 63]) & 0xffff
			}
		}
	}
	for i in 0..4 {
		dst[2 * i] = u8(words[i] & 0xff)
		dst[2 * i + 1] = u8(words[i] >> 8)
	}
}

fn check_block_lens(src []u8, dst []u8) ! {
	if src.len < block_size {
		return error('rc2: block input must be at least ${block_size} bytes, got ${src.len}')
	}
	if dst.len < block_size {
		return error('rc2: block output must be at least ${block_size} bytes, got ${dst.len}')
	}
}

// cbc_encrypt returns `plain` with PKCS#5 padding encrypted in CBC mode, starting with `iv`, with `key` and `effective_bits`.
pub fn cbc_encrypt(key []u8, effective_bits int, iv []u8, plain []u8, a mem.Allocator) ![]u8 {
	if iv.len != block_size {
		return error('rc2: IV must be ${block_size} bytes, got ${iv.len}')
	}
	c :: make_cipher(key, effective_bits)!
	alloc :: __pick_allocator(a, context.@allocator)
	pad_len :: block_size - plain.len % block_size
	out := []u8{len: plain.len + pad_len, @allocator: alloc}
	for i in 0..plain.len {
		out[i] = plain[i]
	}
	for i in plain.len..out.len {
		out[i] = u8(pad_len)
	}
	for start := 0; start < out.len; start += block_size {
		for i in 0..block_size {
			out[start + i] ^= if start == 0 { iv[i] } else { out[start - block_size + i] }
		}
		block := out.slice_view(start, start + block_size)
		c.encrypt_block(block, &block) or { panic(err.msg()) }
	}
	return out
}

// cbc_decrypt returns `data` decrypted in CBC mode, starting with `iv`, with `key` and `effective_bits`.
pub fn cbc_decrypt(key []u8, effective_bits int, iv []u8, data []u8, a mem.Allocator) ![]u8 {
	if iv.len != block_size {
		return error('rc2: IV must be ${block_size} bytes, got ${iv.len}')
	}
	if data.len == 0 || data.len % block_size != 0 {
		return error('rc2: CBC data must be a positive multiple of ${block_size} bytes, got ${data.len}')
	}
	c :: make_cipher(key, effective_bits)!
	alloc :: __pick_allocator(a, context.@allocator)
	out := []u8{len: data.len, @allocator: alloc}
	for start := 0; start < data.len; start += block_size {
		block := out.slice_view(start, start + block_size)
		c.decrypt_block(data.slice_view(start, start + block_size), &block) or { panic(err.msg()) }
		for i in 0..block_size {
			out[start + i] ^= if start == 0 { iv[i] } else { data[start - block_size + i] }
		}
	}
	pad_len :: int(out[out.len - 1])
	is_padding_ok := pad_len >= 1 && pad_len <= block_size
	if is_padding_ok {
		for i in out.len - pad_len..out.len {
			if int(out[i]) != pad_len {
				is_padding_ok = false
			}
		}
	}
	if !is_padding_ok {
		out.free()
		return error('rc2: wrong CBC padding')
	}
	out.trim(out.len - pad_len)
	return out
}
