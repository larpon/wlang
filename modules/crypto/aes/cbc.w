// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import encoding.binary

// cbc_encrypt_blocks encrypts `src` to `dst` in CBC mode, without padding, and sets `iv` to the last ciphertext block.
// NOTE: `dst` can be the same array as `src`. The next call continues the same message with `iv`.
pub fn (c &Cipher) cbc_encrypt_blocks(iv &[]u8, src []u8, dst &[]u8) ! {
	check_cbc_args(iv, src, dst)!
	state := State{}
	for start := 0; start < src.len; start += block_size {
		// each block is xored with previous ciphertext block, or `iv`, if not yet yet encrypted/fresh
		for i in 0..block_size {
			dst[start + i] = src[start + i] ^ if start == 0 { iv[i] } else { dst[start - block_size + i] }
		}
		state.load(dst, start, block_size)
		c.encrypt_state(&state)
		state.store(dst, start, block_size)
	}
	if src.len > 0 {
		for i in 0..block_size {
			iv[i] = dst[src.len - block_size + i]
		}
	}
	state.clear()
}

// cbc_decrypt_blocks decrypts `src` to `dst` in CBC mode, without padding, and sets `iv` to the last ciphertext block.
// NOTE: `dst` can be the same array as `src`. The next call continues the same message with `iv`.
pub fn (c &Cipher) cbc_decrypt_blocks(iv &[]u8, src []u8, dst &[]u8) ! {
	check_cbc_args(iv, src, dst)!
	prev_low := binary.read_le_u64(iv, 0)
	prev_high := binary.read_le_u64(iv, 8)
	ciphertext := State{}
	state := State{}
	// 4 blocks at once so the ciphertext is read before `dst` is written
	for start := 0; start < src.len; start += 4 * block_size {
		len :: if src.len - start < 4 * block_size { src.len - start } else { 4 * block_size }
		for i in 0..len / 8 {
			ciphertext.q[i] = binary.read_le_u64(src, start + i * 8)
		}
		state.load(src, start, len)
		c.decrypt_state(&state)
		state.bits_to_words()
		for i in 0..len / 8 {
			prev :: if i == 0 { prev_low } else if i == 1 { prev_high } else { ciphertext.q[i - 2] }
			binary.write_le_u64(dst, start + i * 8, state.q[i] ^ prev)
		}
		prev_low = ciphertext.q[len / 8 - 2]
		prev_high = ciphertext.q[len / 8 - 1]
	}
	binary.write_le_u64(iv, 0, prev_low)
	binary.write_le_u64(iv, 8, prev_high)
	state.clear()
}

fn check_cbc_args(iv []u8, src []u8, dst []u8) ! {
	if iv.len != block_size {
		return error('aes: CBC IV must be ${block_size} bytes, got ${iv.len}')
	}
	if src.len % block_size != 0 {
		return error('aes: CBC input must be a multiple of ${block_size} bytes, got ${src.len}')
	}
	if dst.len < src.len {
		return error('aes: CBC output must be at least ${src.len} bytes, got ${dst.len}')
	}
}

// cbc_encrypt returns `plain` with PKCS#7 padding encrypted with `key` in CBC mode.
pub fn cbc_encrypt(key []u8, iv []u8, plain []u8, a mem.Allocator) ![]u8 {
	if iv.len != block_size {
		return error('aes: IV must be ${block_size} bytes, got ${iv.len}')
	}
	c := make_cipher(key)!
	alloc :: __pick_allocator(a, context.@allocator)
	pad_len :: block_size - plain.len % block_size
	out := []u8{len: plain.len + pad_len, @allocator: alloc}
	for i in 0..plain.len {
		out[i] = plain[i]
	}
	for i in plain.len..out.len {
		out[i] = u8(pad_len)
	}
	chain := iv.clone(alloc)
	c.cbc_encrypt_blocks(&chain, out, &out) or { panic(err.msg()) }
	chain.free()
	c.clear()
	return out
}

// cbc_decrypt returns `data` decrypted with `key` in CBC mode *without* PKCS#7 padding.
// cbc_decrypt returns an error if the length of `data` is not a multiple of `block_size` or the padding is wrong.
//
// NOTE: Careful not to expose the padding error since it can hint an attacker if changed ciphertext has a correct padding or not.
// In some cases that is enough to find the plaintext. Check a MAC of `data` before calling `cbc_decrypt` to avoid this.
pub fn cbc_decrypt(key []u8, iv []u8, data []u8, a mem.Allocator) ![]u8 {
	if iv.len != block_size {
		return error('aes: IV must be ${block_size} bytes, got ${iv.len}')
	}
	if data.len == 0 || data.len % block_size != 0 {
		return error('aes: CBC data must be a positive multiple of ${block_size} bytes, got ${data.len}')
	}
	c := make_cipher(key)!
	alloc :: __pick_allocator(a, context.@allocator)
	out := []u8{len: data.len, @allocator: alloc}
	chain := iv.clone(alloc)
	c.cbc_decrypt_blocks(&chain, data, &out) or { panic(err.msg()) }
	chain.free()
	c.clear()
	pad_len :: padding_len(out)
	if pad_len == 0 {
		for i in 0..out.len {
			out[i] = 0
		}
		out.free()
		return error('aes: wrong CBC padding')
	}
	out.trim(out.len - pad_len)
	return out
}

// padding_len returns  length of the PKCS#7 padding at end of `data`, or `0` if padding is wrong.
fn padding_len(data []u8) int {
	pad_len :: u32(data[data.len - 1])
	wrong := ((pad_len - 1) | (u32(block_size) - pad_len)) >> 31
	for i in 0..block_size {
		pad_byte :: u32(data[data.len - 1 - i])
		is_in_padding :: (u32(i) - pad_len) >> 31
		wrong |= is_in_padding & ((u32(0) - (pad_byte ^ pad_len)) >> 31)
	}
	return int(pad_len & (wrong - 1))
}
