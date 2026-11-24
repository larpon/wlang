// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem

// hmac writes a HMAC (RFC 2104) of `msg` under `key` to `out` using `h` as hasher.
pub fn hmac(h $T, key []u8, msg []u8, out &[]u8, a mem.Allocator) !
$modify {
	ti :: $typeof(T)
	if ti.kind != .struct {
		$error('hmac.hmac: `h` must be a hasher struct passed by value, like `sha3.make_hasher256()`')
		return false
	}
	if !ti.has_method('write') || !ti.has_method('sum') || !ti.has_method('size') || !ti.has_method('block_size') {
		$error('hmac.hmac: `T` must have methods `write`, `sum`, `size` and `block_size`, like `sha3.Hasher`')
		return false
	}
	return true
} {
	if out.len < h.size() {
		return error('hmac: output must be at least ${h.size()} bytes, got ${out.len}')
	}
	alloc :: __pick_allocator(a, context.@allocator)
	block :: h.block_size()
	scratch := []u8{len: block + h.size(), @allocator: alloc}
	defer {
		scratch.free()
	}
	inner := h
	outer := h
	start(&inner, &outer, key, scratch.slice_view(0, block))!
	inner.write(msg)
	finish(&inner, &outer, scratch.slice_view(block, scratch.len), out)!
}

// start starts HMAC hashers `inner` and `outer` with `key`, using `pad` of block size as scratch.
pub fn start(inner &$T, outer &$T, key []u8, pad &[]u8) !
$modify {
	ti :: $typeof(T)
	if !ti.has_method('write') || !ti.has_method('sum') {
		$error('hmac.start: `T` must have methods `write` and `sum`, like `sha3.Hasher`')
		return false
	}
	return true
} {
	for i in 0..pad.len {
		pad[i] = u8(0)
	}
	if key.len > pad.len {
		key_hash := *inner
		key_hash.write(key)
		key_hash.sum(pad)!
	} else {
		for i in 0..key.len {
			pad[i] = key[i]
		}
	}
	for i in 0..pad.len {
		pad[i] = pad[i] ^ u8(0x36)
	}
	inner.write(pad)
	for i in 0..pad.len {
		pad[i] = pad[i] ^ u8(0x6a) // ipad ^ opad
	}
	outer.write(pad)
}

// finish finishes MAC of message in `inner` and writes it to `out`, using `mid` of digest size as scratch.
pub fn finish(inner &$T, outer &$T, mid &[]u8, out &[]u8) !
$modify {
	ti :: $typeof(T)
	if !ti.has_method('write') || !ti.has_method('sum') {
		$error('hmac.finish: `T` must have methods `write` and `sum`, like `sha3.Hasher`')
		return false
	}
	return true
} {
	inner.sum(mid)!
	outer.write(mid)
	outer.sum(out)!
}

// equal returns `true` if `a` and `b` are the same.
pub fn equal(a []u8, b []u8) bool {
	if a.len != b.len {
		return false
	}
	diff := u8(0)
	for i in 0..a.len {
		diff = diff | (a[i] ^ b[i])
	}
	return diff == u8(0)
}
