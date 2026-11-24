// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `des` implements the DES block cipher (FIPS 46-3), Triple DES EDE (NIST SP 800-67) and Triple DES in CBC mode
// with PKCS#5 padding.
//
// NOTE: DES is broken for security use. Use it for legacy formats only. The S-box table lookups are not
// constant time.
//
// ```w
// data := des.triple_cbc_encrypt(key, iv, 'secret'.bytes())!
// plain := des.triple_cbc_decrypt(key, iv, data)!
// ```
$import mem

pub block_size :: 8 // block size in bytes

c_initial_permutation :: [64]u8{
	// IP
	6, 14, 22, 30, 38, 46, 54, 62,
	4, 12, 20, 28, 36, 44, 52, 60,
	2, 10, 18, 26, 34, 42, 50, 58,
	0, 8, 16, 24, 32, 40, 48, 56,
	7, 15, 23, 31, 39, 47, 55, 63,
	5, 13, 21, 29, 37, 45, 53, 61,
	3, 11, 19, 27, 35, 43, 51, 59,
	1, 9, 17, 25, 33, 41, 49, 57,
}
c_final_permutation :: [64]u8{
	// inverse IP
	24, 56, 16, 48, 8, 40, 0, 32,
	25, 57, 17, 49, 9, 41, 1, 33,
	26, 58, 18, 50, 10, 42, 2, 34,
	27, 59, 19, 51, 11, 43, 3, 35,
	28, 60, 20, 52, 12, 44, 4, 36,
	29, 61, 21, 53, 13, 45, 5, 37,
	30, 62, 22, 54, 14, 46, 6, 38,
	31, 63, 23, 55, 15, 47, 7, 39,
}
c_expansion :: [48]u8{
	// E, 32 to 48 bits
	0, 31, 30, 29, 28, 27, 28, 27,
	26, 25, 24, 23, 24, 23, 22, 21,
	20, 19, 20, 19, 18, 17, 16, 15,
	16, 15, 14, 13, 12, 11, 12, 11,
	10, 9, 8, 7, 8, 7, 6, 5,
	4, 3, 4, 3, 2, 1, 0, 31,
}
c_permutation :: [32]u8{
	// P of the S-box output
	16, 25, 12, 11, 3, 20, 4, 15,
	31, 17, 9, 6, 27, 14, 1, 22,
	30, 24, 8, 18, 0, 5, 29, 23,
	13, 19, 2, 26, 10, 21, 28, 7,
}
c_permuted_choice1 :: [56]u8{
	// PC-1, 64 key bits to 56
	7, 15, 23, 31, 39, 47, 55, 63,
	6, 14, 22, 30, 38, 46, 54, 62,
	5, 13, 21, 29, 37, 45, 53, 61,
	4, 12, 20, 28, 1, 9, 17, 25,
	33, 41, 49, 57, 2, 10, 18, 26,
	34, 42, 50, 58, 3, 11, 19, 27,
	35, 43, 51, 59, 36, 44, 52, 60,
}
c_permuted_choice2 :: [48]u8{
	// PC-2, 56 key bits to 48 bit subkey
	42, 39, 45, 32, 55, 51, 53, 28,
	41, 50, 35, 46, 33, 37, 44, 52,
	30, 48, 40, 49, 29, 36, 43, 54,
	15, 4, 25, 19, 9, 1, 26, 16,
	5, 11, 23, 8, 12, 7, 17, 0,
	22, 3, 10, 14, 6, 20, 27, 24,
}
c_key_rotations :: [16]u8{
	// left rotations of key halves
	1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1,
}
c_sboxes :: [512]u8{
	// S1 - S8
	14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7,
	0, 15, 7, 4, 14, 2, 13, 1, 10, 6, 12, 11, 9, 5, 3, 8,
	4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0,
	15, 12, 8, 2, 4, 9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
	15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10,
	3, 13, 4, 7, 15, 2, 8, 14, 12, 0, 1, 10, 6, 9, 11, 5,
	0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15,
	13, 8, 10, 1, 3, 15, 4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
	10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8,
	13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5, 14, 12, 11, 15, 1,
	13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7,
	1, 10, 13, 0, 6, 9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
	7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15,
	13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2, 12, 1, 10, 14, 9,
	10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4,
	3, 15, 0, 6, 10, 1, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
	2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9,
	14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15, 10, 3, 9, 8, 6,
	4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14,
	11, 8, 12, 7, 1, 14, 2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
	12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11,
	10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13, 14, 0, 11, 3, 8,
	9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6,
	4, 3, 2, 12, 9, 5, 15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
	4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1,
	13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5, 12, 2, 15, 8, 6,
	1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2,
	6, 11, 13, 8, 1, 4, 10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
	13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7,
	1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6, 11, 0, 14, 9, 2,
	7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8,
	2, 1, 14, 7, 4, 10, 8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
}

pub struct Cipher {
	subkeys [16]u64
}

pub struct TripleCipher {
	first  Cipher
	second Cipher
	third  Cipher
}

// make_cipher returns a DES `Cipher` for an 8 byte `key`.
pub fn make_cipher(key []u8) !Cipher {
	if key.len != 8 {
		return error('des: key must be 8 bytes, got ${key.len}')
	}
	return make_cipher_of(load_u64(key, 0))
}

// make_triple_cipher returns a `TripleCipher` for a 24 byte `key` (K1, K2, K3) or a 16 byte `key` (K1, K2, K3 = K1).
pub fn make_triple_cipher(key []u8) !TripleCipher {
	if key.len != 16 && key.len != 24 {
		return error('des: Triple DES key must be 16 or 24 bytes, got ${key.len}')
	}
	return TripleCipher{
		first:  make_cipher_of(load_u64(key, 0))
		second: make_cipher_of(load_u64(key, 8))
		third:  make_cipher_of(load_u64(key, if key.len == 24 { 16 } else { 0 }))
	}
}

fn make_cipher_of(key u64) Cipher {
	c := Cipher{}
	permuted_key :: permute_bits(key, c_permuted_choice1)
	left := u32(permuted_key >> 28)
	right := u32(permuted_key & 0xfffffff)
	for i in 0..16 {
		shift :: u32(c_key_rotations[i])
		left = ((left << shift) | (left >> (28 - shift))) & 0xfffffff
		right = ((right << shift) | (right >> (28 - shift))) & 0xfffffff
		c.subkeys[i] = permute_bits(u64(left) << 28 | u64(right), c_permuted_choice2)
	}
	return c
}

// encrypt_block encrypts first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &Cipher) encrypt_block(src []u8, dst &[]u8) ! {
	check_block_lens(src, dst)!
	store_u64(dst, 0, c.crypt(load_u64(src, 0), false))
}

// decrypt_block decrypts first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &Cipher) decrypt_block(src []u8, dst &[]u8) ! {
	check_block_lens(src, dst)!
	store_u64(dst, 0, c.crypt(load_u64(src, 0), true))
}

// encrypt_block encrypts first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &TripleCipher) encrypt_block(src []u8, dst &[]u8) ! {
	check_block_lens(src, dst)!
	store_u64(dst, 0, c.encrypt(load_u64(src, 0)))
}

// decrypt_block decrypts first `block_size` bytes of `src` to `dst`.
// NOTE: `dst` can be the same array as `src`
pub fn (c &TripleCipher) decrypt_block(src []u8, dst &[]u8) ! {
	check_block_lens(src, dst)!
	store_u64(dst, 0, c.decrypt(load_u64(src, 0)))
}

fn (c &TripleCipher) encrypt(block u64) u64 {
	return c.third.crypt(c.second.crypt(c.first.crypt(block, false), true), false)
}

fn (c &TripleCipher) decrypt(block u64) u64 {
	return c.first.crypt(c.second.crypt(c.third.crypt(block, true), false), true)
}

fn (c &Cipher) crypt(block u64, is_decrypt bool) u64 {
	permuted :: permute_bits(block, c_initial_permutation)
	left := u32(permuted >> 32)
	right := u32(permuted & 0xffffffff)
	for i in 0..16 {
		subkey :: if is_decrypt { c.subkeys[15 - i] } else { c.subkeys[i] }
		next :: left ^ feistel(right, subkey)
		left = right
		right = next
	}
	return permute_bits(u64(right) << 32 | u64(left), c_final_permutation)
}

// feistel returns DES round function f of the half block `right` and `subkey`.
fn feistel(right u32, subkey u64) u32 {
	expanded :: permute_bits(u64(right), c_expansion) ^ subkey
	substituted := u64(0)
	for box in 0..8 {
		six_bits :: int((expanded >> u64(42 - 6 * box)) & 0x3f)
		row :: ((six_bits >> 4) & 2) | (six_bits & 1)
		col :: (six_bits >> 1) & 0xf
		substituted |= u64(c_sboxes[box * 64 + row * 16 + col]) << u64(28 - 4 * box)
	}
	return u32(permute_bits(substituted, c_permutation))
}

// permute_bits returns the bits of `src` at the positions in `table`, first one as most significant bit.
fn permute_bits(src u64, table $T) u64 {
	out := u64(0)
	for position in 0..table.len {
		bit :: (src >> u64(table[position])) & 1
		out |= bit << u64(table.len - 1 - position)
	}
	return out
}

fn check_block_lens(src []u8, dst []u8) ! {
	if src.len < block_size {
		return error('des: block input must be at least ${block_size} bytes, got ${src.len}')
	}
	if dst.len < block_size {
		return error('des: block output must be at least ${block_size} bytes, got ${dst.len}')
	}
}

fn load_u64(bytes []u8, start int) u64 {
	value := u64(0)
	for i in 0..8 {
		value = value << 8 | u64(bytes[start + i])
	}
	return value
}

fn store_u64(bytes &[]u8, start int, value u64) {
	for i in 0..8 {
		bytes[start + i] = u8((value >> u64(56 - 8 * i)) & 0xff)
	}
}

// triple_cbc_encrypt returns `plain` with PKCS#5 padding encrypted with Triple DES `key` in CBC mode, starting with `iv`.
pub fn triple_cbc_encrypt(key []u8, iv []u8, plain []u8, a mem.Allocator) ![]u8 {
	if iv.len != block_size {
		return error('des: IV must be ${block_size} bytes, got ${iv.len}')
	}
	c :: make_triple_cipher(key)!
	alloc :: __pick_allocator(a, context.@allocator)
	pad_len :: block_size - plain.len % block_size
	out := []u8{len: plain.len + pad_len, @allocator: alloc}
	for i in 0..plain.len {
		out[i] = plain[i]
	}
	for i in plain.len..out.len {
		out[i] = u8(pad_len)
	}
	prev := load_u64(iv, 0)
	for start := 0; start < out.len; start += block_size {
		prev = c.encrypt(load_u64(out, start) ^ prev)
		store_u64(&out, start, prev)
	}
	return out
}

// triple_cbc_decrypt returns `data` decrypted with Triple DES `key` in CBC mode, starting with `iv`, without PKCS#5 padding.
pub fn triple_cbc_decrypt(key []u8, iv []u8, data []u8, a mem.Allocator) ![]u8 {
	if iv.len != block_size {
		return error('des: IV must be ${block_size} bytes, got ${iv.len}')
	}
	if data.len == 0 || data.len % block_size != 0 {
		return error('des: CBC data must be a positive multiple of ${block_size} bytes, got ${data.len}')
	}
	c :: make_triple_cipher(key)!
	alloc :: __pick_allocator(a, context.@allocator)
	out := []u8{len: data.len, @allocator: alloc}
	prev := load_u64(iv, 0)
	for start := 0; start < data.len; start += block_size {
		block :: load_u64(data, start)
		store_u64(&out, start, c.decrypt(block) ^ prev)
		prev = block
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
		return error('des: wrong CBC padding')
	}
	out.trim(out.len - pad_len)
	return out
}
