// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import crypto.hmac

// key writes a PBKDF2 (RFC 8018) key `password` and `salt` after `rounds` rounds to `out`.
pub fn key(h $T, password []u8, salt []u8, rounds int, out []u8, a mem.Allocator) !
$modify {
	ti :: $typeof(T)
	if ti.kind != TypeInfoKind.struct {
		$error('pbkdf2.key: `h` must be a hasher struct passed by value, like `sha3.make_hasher256()`')
		return false
	}
	if !ti.has_method('write') || !ti.has_method('sum') || !ti.has_method('size') || !ti.has_method('block_size') {
		$error('pbkdf2.key: `T` must have methods `write`, `sum`, `size` and `block_size`, like `sha3.Hasher`')
		return false
	}
	return true
} {
	if rounds < 1 {
		return error('pbkdf2: rounds must be at least 1, got ${rounds}')
	}
	alloc :: __pick_allocator(a, context.@allocator)
	block :: h.block_size()
	size :: h.size()
	scratch := []u8{len: block + size * 2 + 4, @allocator: alloc}
	defer {
		scratch.free()
	}
	mid := scratch.slice_view(block, block + size)
	prf := scratch.slice_view(block + size, block + size * 2)
	block_index := scratch.slice_view(block + size * 2, scratch.len)
	inner := h
	outer := h
	hmac.start(&inner, &outer, password, scratch.slice_view(0, block))
	// output block i is the xor of all rounds of HMAC(password, salt || i) + last truncated
	for start := 0; start < out.len; start += size {
		index :: start / size + 1
		block_index[0] = u8(index >> 24)
		block_index[1] = u8(index >> 16)
		block_index[2] = u8(index >> 8)
		block_index[3] = u8(index)
		take :: int_min(size, out.len - start)
		round_inner := inner
		round_outer := outer
		round_inner.write(salt)
		round_inner.write(block_index)
		hmac.finish(&round_inner, &round_outer, mid, prf)
		for i in 0..take {
			out[start + i] = prf[i]
		}
		for _ in 1..rounds {
			round_inner = inner
			round_outer = outer
			round_inner.write(prf)
			hmac.finish(&round_inner, &round_outer, mid, prf)
			for i in 0..take {
				out[start + i] = out[start + i] ^ prf[i]
			}
		}
	}
}
