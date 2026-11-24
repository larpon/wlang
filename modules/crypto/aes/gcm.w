// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import encoding.binary
$import math.bits

pub gcm_nonce_size :: 12
pub gcm_tag_size :: 16

pub struct GCM {
	cipher            Cipher
	hash_key          Block128
	hash_key_reversed Block128
}

// Block128 is a big endian 128 bit block
struct Block128 {
	high u64
	low  u64
}

// make_gcm returns a `GCM` for 16, 24 or 32 byte `key`s.
pub fn make_gcm(key []u8) !GCM {
	g := GCM{
		cipher: make_cipher(key)!
	}

	// hash key is the encrypted zero block
	state := State{}
	g.cipher.encrypt_state(&state)
	state.bits_to_words()
	g.hash_key.high = bits.reverse_bytes_64(state.q[0])
	g.hash_key.low = bits.reverse_bytes_64(state.q[1])
	g.hash_key_reversed.high = bits.reverse_64(g.hash_key.high)
	g.hash_key_reversed.low = bits.reverse_64(g.hash_key.low)
	state.clear()
	return g
}

// clear sets the round keys and the hash key of `g` to zeros.
pub fn (g &GCM) clear() {
	g.cipher.clear()
	g.hash_key = Block128{}
	g.hash_key_reversed = Block128{}
}

// seal returns `plain` encrypted with `nonce`.
pub fn (g &GCM) seal(nonce []u8, plain []u8, additional_data []u8, a mem.Allocator) ![]u8 {
	if nonce.len != gcm_nonce_size {
		return error('aes: GCM nonce must be ${gcm_nonce_size} bytes, got ${nonce.len}')
	}
	alloc :: __pick_allocator(a, context.@allocator)
	out := []u8{len: plain.len + gcm_tag_size, @allocator: alloc}
	tag_mask := Block128{}
	counter := g.make_counter(nonce, &tag_mask)
	counter.xor_key_stream(&g.cipher, plain, &out)
	counter.key_stream.clear()
	tag :: g.compute_tag(additional_data, out.slice_view(0, plain.len), &tag_mask)
	binary.write_be_u64(&out, plain.len, tag.high)
	binary.write_be_u64(&out, plain.len + 8, tag.low)
	return out
}

// open returns `data` from `seal` decrypted with `nonce`.
pub fn (g &GCM) open(nonce []u8, data []u8, additional_data []u8, a mem.Allocator) ![]u8 {
	if nonce.len != gcm_nonce_size {
		return error('aes: GCM nonce must be ${gcm_nonce_size} bytes, got ${nonce.len}')
	}
	if data.len < gcm_tag_size {
		return error('aes: GCM data must be at least ${gcm_tag_size} bytes, got ${data.len}')
	}
	plain_len :: data.len - gcm_tag_size
	ciphertext :: data.slice_view(0, plain_len)
	tag_mask := Block128{}
	counter := g.make_counter(nonce, &tag_mask)
	tag :: g.compute_tag(additional_data, ciphertext, &tag_mask)
	// no branch depends on the bytes that differ
	diff :: (tag.high ^ binary.read_be_u64(data, plain_len)) | (tag.low ^ binary.read_be_u64(data, plain_len + 8))
	if diff != 0 {
		counter.key_stream.clear()
		return error('aes: GCM authentication failed')
	}
	alloc :: __pick_allocator(a, context.@allocator)
	out := []u8{len: plain_len, @allocator: alloc}
	counter.xor_key_stream(&g.cipher, ciphertext, &out)
	counter.key_stream.clear()
	return out
}

// make_counter returns the counter of the ciphertext of `nonce` and sets `tag_mask` to encrypted first counter block.
fn (g &GCM) make_counter(nonce []u8, tag_mask &Block128) Counter {
	counter := Counter{
		high:         binary.read_be_u64(nonce, 0)
		low:          (u64(binary.read_be_u32(nonce, 8)) << 32) | 1
		is_counter32: true
	}
	counter.make_key_stream(&g.cipher)
	tag_mask.high = bits.reverse_bytes_64(counter.key_stream.q[0])
	tag_mask.low = bits.reverse_bytes_64(counter.key_stream.q[1])
	counter.used = block_size
	return counter
}

fn (g &GCM) compute_tag(additional_data []u8, ciphertext []u8, tag_mask &Block128) Block128 {
	sum := Block128{}
	g.hash_blocks(&sum, additional_data)
	g.hash_blocks(&sum, ciphertext)
	sum.high ^= u64(additional_data.len) * 8
	sum.low ^= u64(ciphertext.len) * 8
	g.multiply_by_hash_key(&sum)
	sum.high ^= tag_mask.high
	sum.low ^= tag_mask.low
	return sum
}

fn (g &GCM) hash_blocks(sum &Block128, data []u8) {
	for start := 0; start < data.len; start += block_size {
		if data.len - start >= block_size {
			sum.high ^= binary.read_be_u64(data, start)
			sum.low ^= binary.read_be_u64(data, start + 8)
		} else {
			for i in start..data.len {
				shift :: u64(8 * (7 - (i - start) % 8))
				if i - start < 8 {
					sum.high ^= u64(data[i]) << shift
				} else {
					sum.low ^= u64(data[i]) << shift
				}
			}
		}
		g.multiply_by_hash_key(sum)
	}
}

fn (g &GCM) multiply_by_hash_key(x &Block128) {
	// Karatsuba with 64 bit carryless products. High halves are low halves of the bit products reversed values.
	// The 256 bit product is then reduced via modulo `x^128 + x^7 + x^2 + x + 1` ... JEBUS
	x_low_reversed :: bits.reverse_64(x.low)
	x_high_reversed :: bits.reverse_64(x.high)
	h :: g.hash_key
	hr :: g.hash_key_reversed
	z0 := carryless_multiply(x.low, h.low)
	z1 := carryless_multiply(x.high, h.high)
	z2 := carryless_multiply(x.low ^ x.high, h.low ^ h.high)
	z0_high := carryless_multiply(x_low_reversed, hr.low)
	z1_high := carryless_multiply(x_high_reversed, hr.high)
	z2_high := carryless_multiply(x_low_reversed ^ x_high_reversed, hr.low ^ hr.high)
	z2 ^= z0 ^ z1
	z2_high ^= z0_high ^ z1_high
	z0_high = bits.reverse_64(z0_high) >> 1
	z1_high = bits.reverse_64(z1_high) >> 1
	z2_high = bits.reverse_64(z2_high) >> 1
	v0 := z0
	v1 := z0_high ^ z2
	v2 := z1 ^ z2_high
	v3 := z1_high
	// product of bit reversed values is 1 bit too low
	v3 = (v3 << 1) | (v2 >> 63)
	v2 = (v2 << 1) | (v1 >> 63)
	v1 = (v1 << 1) | (v0 >> 63)
	v0 = v0 << 1
	v2 ^= v0 ^ (v0 >> 1) ^ (v0 >> 2) ^ (v0 >> 7)
	v1 ^= (v0 << 63) ^ (v0 << 62) ^ (v0 << 57)
	v3 ^= v1 ^ (v1 >> 1) ^ (v1 >> 2) ^ (v1 >> 7)
	v2 ^= (v1 << 63) ^ (v1 << 62) ^ (v1 << 57)
	x.high = v3
	x.low = v2
}

fn carryless_multiply(x u64, y u64) u64 {
	x0 :: x & 0x1111111111111111
	x1 :: x & 0x2222222222222222
	x2 :: x & 0x4444444444444444
	x3 :: x & 0x8888888888888888
	y0 :: y & 0x1111111111111111
	y1 :: y & 0x2222222222222222
	y2 :: y & 0x4444444444444444
	y3 :: y & 0x8888888888888888
	z0 :: (x0 * y0) ^ (x1 * y3) ^ (x2 * y2) ^ (x3 * y1)
	z1 :: (x0 * y1) ^ (x1 * y0) ^ (x2 * y3) ^ (x3 * y2)
	z2 :: (x0 * y2) ^ (x1 * y1) ^ (x2 * y0) ^ (x3 * y3)
	z3 :: (x0 * y3) ^ (x1 * y2) ^ (x2 * y1) ^ (x3 * y0)
	return (z0 & 0x1111111111111111) | (z1 & 0x2222222222222222) | (z2 & 0x4444444444444444) | (z3 & 0x8888888888888888)
}
