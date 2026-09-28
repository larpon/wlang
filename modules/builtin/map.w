// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// __wymum sets `*a` and `*b` to the low and high 64 bits of `*a * *b` (wyhash's `_wymum`).
fn __wymum(a &u64, b &u64) {
	mask :: u64(0xFFFFFFFF)
	ha :: *a >> u64(32)
	hb :: *b >> u64(32)
	la :: *a & mask
	lb :: *b & mask
	rh :: ha * hb
	rm0 :: ha * lb
	rm1 :: hb * la
	rl :: la * lb
	t :: rl + (rm0 << u64(32))
	c := if t < rl { u64(1) } else { u64(0) }
	lo :: t + (rm1 << u64(32))
	if lo < t {
		c = c + u64(1)
	}
	*a = lo
	*b = rh + (rm0 >> u64(32)) + (rm1 >> u64(32)) + c
}

fn __wymix(a0 u64, b0 u64) u64 {
	a := a0
	b := b0
	__wymum(&a, &b)
	return a ^ b
}

fn __wyr3(p &u8, k u64) u64 {
	b0 :: u64(*(&u8(p)))
	b1 :: u64(*(&u8(p + isize(k >> u64(1)))))
	b2 :: u64(*(&u8(p + isize(k - u64(1)))))
	return (b0 << u64(16)) | (b1 << u64(8)) | b2
}

fn __wyhash64(a0 u64, b0 u64) u64 {
	wyp0 :: u64(0x2d358dccaa6c78a5)
	wyp1 :: u64(0x8bb84b93962eacc9)
	a := a0 ^ wyp0
	b := b0 ^ wyp1
	__wymum(&a, &b)
	return __wymix(a ^ wyp0, b ^ wyp1)
}

fn __wyhash(key &u8, len u64, seed0 u64) u64 {
	s0 :: u64(0x2d358dccaa6c78a5)
	s1 :: u64(0x8bb84b93962eacc9)
	s2 :: u64(0x4b33a62ed433d4a3)
	s3 :: u64(0x4d5a2da51de1aa47)
	seed := seed0 ^ __wymix(seed0 ^ s0, s1)
	a := u64(0)
	b := u64(0)
	if len <= u64(16) {
		if len >= u64(4) {
			q :: (len >> u64(3)) << u64(2)
			a = (u64(*(&u32(key))) << u64(32)) | u64(*(&u32(key + isize(q))))
			b = (u64(*(&u32(key + isize(len - u64(4))))) << u64(32)) | u64(*(&u32(key + isize(len - u64(4) - q))))
		} else {
			if len > u64(0) {
				a = __wyr3(key, len)
			}
		}
	} else {
		i := len
		pp := key
		if i > u64(48) {
			see1 := seed
			see2 := seed
			for i > u64(48) {
				seed = __wymix(*(&u64(pp)) ^ s1, *(&u64(pp + isize(8))) ^ seed)
				see1 = __wymix(*(&u64(pp + isize(16))) ^ s2, *(&u64(pp + isize(24))) ^ see1)
				see2 = __wymix(*(&u64(pp + isize(32))) ^ s3, *(&u64(pp + isize(40))) ^ see2)
				pp = pp + isize(48)
				i = i - u64(48)
			}
			seed = seed ^ see1 ^ see2
		}
		for i > u64(16) {
			seed = __wymix(*(&u64(pp)) ^ s1, *(&u64(pp + isize(8))) ^ seed)
			i = i - u64(16)
			pp = pp + isize(16)
		}
		a = *(&u64(pp + isize(i - u64(16))))
		b = *(&u64(pp + isize(i - u64(8))))
	}
	a = a ^ s1
	b = b ^ seed
	__wymum(&a, &b)
	return __wymix(a ^ s0 ^ len, b ^ s1)
}

pub struct MapDenseArray {
	key_bytes   int
	value_bytes int
	cap         int
	len         int
	deletes     u32
	all_deleted &u8
	keys        &void
	values      &void
	allocator   mem.Allocator // sat by `__new_dense_array`, used for every (re)alloc/free
}

fn __new_dense_array(key_bytes int, value_bytes int, allocator mem.Allocator) MapDenseArray {
	cap :: 8
	return MapDenseArray{
		key_bytes:   key_bytes
		value_bytes: value_bytes
		cap:         cap
		len:         0
		deletes:     u32(0)
		all_deleted: nil
		keys:        allocator.alloc(u64(cap * key_bytes))
		values:      allocator.alloc(u64(cap * value_bytes))
		allocator:   allocator
	}
}

pub struct MapIdxMeta {
	index u32
	meta  u32
}

pub struct map {
	key_bytes       int
	value_bytes     int
	key_kind        int
	even_index      u32
	cached_hashbits int
	shift           u64
	key_values      MapDenseArray
	metas           &u32
	extra_metas     u32
	len             int
	allocator       mem.Allocator // sat by `__new_map_alloc`, used for every metas (re)alloc/free
}

// __new_map_alloc builds an empty map, allocating via `allocator`.
// NOTE: declared before `__new_map` (which calls it) so script mode declaration order works.
fn __new_map_alloc(key_bytes int, value_bytes int, key_kind int, allocator mem.Allocator) map {
	init_capacity :: u32(32)
	extra :: u32(4)
	count :: init_capacity + extra
	metas :: &u32(allocator.alloc(u64(count * u32(4))))
	mem.memset(metas, 0, isize(count * u32(4)))
	return map{
		key_bytes:       key_bytes
		value_bytes:     value_bytes
		key_kind:        key_kind
		even_index:      init_capacity - u32(2)
		cached_hashbits: 16
		shift:           u64(5)
		key_values:      __new_dense_array(key_bytes, value_bytes, allocator)
		metas:           metas
		extra_metas:     extra
		len:             0
		allocator:       allocator
	}
}

// __new_map builds an empty map using `context.@allocator`.
// CAT desugars `#{...}` / `#[K]V{}` to this + `.set` calls.
fn __new_map(key_bytes int, value_bytes int, key_kind int) map {
	return __new_map_alloc(key_bytes, value_bytes, key_kind, context.@allocator)
}

// Internal helpers are functions (not methods) taking `m &map`, just like `array.w`.

fn __map_mget(m &map, i u32) u32 {
	return *(m.metas + isize(i) * isize(4))
}

fn __map_mset(m &map, i u32, v u32) {
	*(m.metas + isize(i) * isize(4)) = v
}

fn __map_kv_key(m &map, i int) &void {
	return m.key_values.keys + isize(i) * isize(m.key_values.key_bytes)
}

fn __map_kv_value(m &map, i int) &void {
	return m.key_values.values + isize(i) * isize(m.key_values.value_bytes)
}

// NOTE: helper for CAT desugaring of `for k, v in m` (`0..__map_kv_len(&m)`)
fn __map_kv_len(m &map) int {
	return m.key_values.len
}

fn __map_kv_has_index(m &map, i int) bool {
	return m.key_values.deletes == u32(0) || *(m.key_values.all_deleted + isize(i)) == u8(0)
}

fn __map_hash(m &map, pkey &void) u64 {
	if m.key_kind == 1 {
		sp :: &string(pkey)
		return __wyhash(sp.str, u64(sp.len), u64(0))
	}
	if m.key_bytes == 8 {
		return __wyhash64(*(&u64(pkey)), u64(0))
	}
	if m.key_bytes == 4 {
		return __wyhash64(u64(*(&u32(pkey))), u64(0))
	}
	if m.key_bytes == 2 {
		return __wyhash64(u64(*(&u16(pkey))), u64(0))
	}
	return __wyhash64(u64(*(&u8(pkey))), u64(0))
}

fn __map_keys_eq(m &map, a &void, b &void) bool {
	if m.key_kind == 1 {
		sa :: &string(a)
		sb :: &string(b)
		if sa.len != sb.len {
			return false
		}
		return mem.memcmp(sa.str, sb.str, isize(sa.len)) == 0
	}
	return mem.memcmp(a, b, isize(m.key_bytes)) == 0
}

fn __map_key_to_index(m &map, pkey &void) MapIdxMeta {
	h :: __map_hash(m, pkey)
	index :: u32(h & u64(m.even_index))
	meta :: (u32(h >> m.shift) & u32(0x00FFFFFF)) | u32(0x01000000)
	return MapIdxMeta{index: index, meta: meta}
}

fn __map_meta_less(m &map, index0 u32, meta0 u32) MapIdxMeta {
	index := index0
	meta := meta0
	for meta < __map_mget(m, index) {
		index = index + u32(2)
		meta = meta + u32(0x01000000)
	}
	return MapIdxMeta{index: index, meta: meta}
}

fn __map_ensure_extra_metas(m &map, probe_count u32) {
	if (probe_count << u32(1)) == m.extra_metas {
		old_mem_size :: m.even_index + u32(2) + m.extra_metas
		m.extra_metas = m.extra_metas + u32(4)
		mem_size :: m.even_index + u32(2) + m.extra_metas
		// Grow metas via alloc+copy+free, zeroing only the new tail (existing metas are kept).
		new_metas :: &u32(m.allocator.alloc(u64(mem_size * u32(4))))
		mem.memcpy(new_metas, m.metas, isize(old_mem_size * u32(4)))
		mem.memset(new_metas + isize(old_mem_size * u32(4)), 0, isize(u32(4) * u32(4)))
		m.allocator.free(m.metas)
		m.metas = new_metas
		if probe_count == u32(252) {
			panic('map: probe overflow')
		}
	}
}

fn __map_meta_greater(m &map, index0 u32, meta0 u32, kvi u32) {
	meta := meta0
	index := index0
	kv_index := kvi
	for __map_mget(m, index) != u32(0) {
		if meta > __map_mget(m, index) {
			tmp_meta :: __map_mget(m, index)
			__map_mset(m, index, meta)
			meta = tmp_meta
			tmp_index :: __map_mget(m, index + u32(1))
			__map_mset(m, index + u32(1), kv_index)
			kv_index = tmp_index
		}
		index = index + u32(2)
		meta = meta + u32(0x01000000)
	}
	__map_mset(m, index, meta)
	__map_mset(m, index + u32(1), kv_index)
	probe_count :: (meta >> u32(24)) - u32(1)
	__map_ensure_extra_metas(m, probe_count)
}

// __map_kv_expand makes room for one more key-value in `key_values` and returns its index.
fn __map_kv_expand(m &map) int {
	if m.key_values.cap == m.key_values.len {
		old_cap :: m.key_values.cap
		m.key_values.cap = m.key_values.cap + (m.key_values.cap >> 3)
		// Grow via alloc+copy+free (arena-safe, like `array.__array_ensure_cap`).
		new_keys :: m.key_values.allocator.alloc(u64(m.key_values.key_bytes * m.key_values.cap))
		mem.memcpy(new_keys, m.key_values.keys, isize(m.key_values.key_bytes * old_cap))
		m.key_values.allocator.free(m.key_values.keys)
		m.key_values.keys = new_keys
		new_values :: m.key_values.allocator.alloc(u64(m.key_values.value_bytes * m.key_values.cap))
		mem.memcpy(new_values, m.key_values.values, isize(m.key_values.value_bytes * old_cap))
		m.key_values.allocator.free(m.key_values.values)
		m.key_values.values = new_values
		if m.key_values.deletes != u32(0) {
			new_ad :: &u8(m.key_values.allocator.alloc(u64(m.key_values.cap)))
			mem.memcpy(new_ad, m.key_values.all_deleted, isize(old_cap))
			mem.memset(new_ad + isize(m.key_values.len), 0, isize(m.key_values.cap - m.key_values.len))
			m.key_values.allocator.free(m.key_values.all_deleted)
			m.key_values.all_deleted = new_ad
		}
	}
	push_index :: m.key_values.len
	if m.key_values.deletes != u32(0) {
		*(m.key_values.all_deleted + isize(push_index)) = u8(0)
	}
	m.key_values.len = m.key_values.len + 1
	return push_index
}

// __map_kv_delete_at marks key-value index `i` as deleted.
fn __map_kv_delete_at(m &map, i int) {
	if m.key_values.deletes == u32(0) {
		m.key_values.all_deleted = &u8(m.key_values.allocator.alloc(u64(m.key_values.cap)))
		mem.memset(m.key_values.all_deleted, 0, isize(m.key_values.cap))
	}
	m.key_values.deletes = m.key_values.deletes + u32(1)
	*(m.key_values.all_deleted + isize(i)) = u8(1)
}

fn __map_rehash(m &map) {
	meta_bytes :: u32(4) * (m.even_index + u32(2) + m.extra_metas)
	__map_reserve(m, meta_bytes)
}

fn __map_reserve(m &map, meta_bytes u32) {
	new_metas :: &u32(m.allocator.alloc(u64(meta_bytes)))
	mem.memset(new_metas, 0, isize(meta_bytes))
	m.allocator.free(m.metas)
	m.metas = new_metas
	i := 0
	for i < m.key_values.len {
		if __map_kv_has_index(m, i) {
			pkey :: __map_kv_key(m, i)
			im :: __map_key_to_index(m, pkey)
			iml :: __map_meta_less(m, im.index, im.meta)
			__map_meta_greater(m, iml.index, iml.meta, u32(i))
		}
		i = i + 1
	}
}

fn __map_cached_rehash(m &map, old_cap u32) {
	old_metas :: m.metas
	new_count :: m.even_index + u32(2) + m.extra_metas
	m.metas = &u32(m.allocator.alloc(u64(new_count * u32(4))))
	mem.memset(m.metas, 0, isize(new_count * u32(4)))
	old_extra_metas :: m.extra_metas
	i := u32(0)
	for i <= old_cap + old_extra_metas {
		om :: *(old_metas + isize(i) * isize(4))
		if om != u32(0) {
			old_probe_count :: ((om >> u32(24)) - u32(1)) << u32(1)
			old_index :: (i - old_probe_count) & (m.even_index >> u32(1))
			idx :: (old_index | (om << u32(m.shift))) & m.even_index
			mt :: (om & u32(0x00FFFFFF)) | u32(0x01000000)
			iml :: __map_meta_less(m, idx, mt)
			kv_index :: *(old_metas + isize(i + u32(1)) * isize(4))
			__map_meta_greater(m, iml.index, iml.meta, kv_index)
		}
		i = i + u32(2)
	}
	m.allocator.free(old_metas)
}

fn __map_expand(m &map) {
	old_cap :: m.even_index
	m.even_index = ((m.even_index + u32(2)) << u32(1)) - u32(2)
	if m.cached_hashbits == 0 {
		m.shift = m.shift + u64(16)
		m.cached_hashbits = 16
		__map_rehash(m)
	} else {
		__map_cached_rehash(m, old_cap)
		m.cached_hashbits = m.cached_hashbits - 1
	}
}

// __map_get_check returns a pointer to the stored value bytes, or `nil` if `key` is absent.
fn __map_get_check(m &map, key &void) &void {
	if m.metas == nil {
		return nil // TODO: what does an empty map contain if queried?? See "map_zero_value_read.w"
	}
	h :: __map_hash(m, key)
	index := u32(h & u64(m.even_index))
	meta := (u32(h >> m.shift) & u32(0x00FFFFFF)) | u32(0x01000000)
	for {
		if meta == *(m.metas + isize(index) * isize(4)) {
			kv_index :: isize(*(m.metas + isize(index + u32(1)) * isize(4)))
			pkey :: m.key_values.keys + kv_index * isize(m.key_values.key_bytes)
			if __map_keys_eq(m, key, pkey) {
				return m.key_values.values + kv_index * isize(m.key_values.value_bytes)
			}
		}
		index = index + u32(2)
		meta = meta + u32(0x01000000)
		if meta > *(m.metas + isize(index) * isize(4)) {
			break
		}
	}
	return nil
}

// __map_set inserts or overwrites the value for `key`. `key`/`value` are pointers to the raw bytes.
fn __map_set(m &map, key &void, value &void) {
	if u64(m.len) * u64(10) > u64(m.even_index) * u64(4) {
		__map_expand(m)
	}
	im :: __map_key_to_index(m, key)
	iml :: __map_meta_less(m, im.index, im.meta)
	index := iml.index
	meta := iml.meta
	for meta == __map_mget(m, index) {
		kv_index :: int(__map_mget(m, index + u32(1)))
		pkey :: __map_kv_key(m, kv_index)
		if __map_keys_eq(m, key, pkey) {
			mem.memcpy(__map_kv_value(m, kv_index), value, isize(m.value_bytes))
			return
		}
		index = index + u32(2)
		meta = meta + u32(0x01000000)
	}
	new_kv :: __map_kv_expand(m)
	mem.memcpy(__map_kv_key(m, new_kv), key, isize(m.key_bytes))
	mem.memcpy(__map_kv_value(m, new_kv), value, isize(m.value_bytes))
	__map_meta_greater(m, index, meta, u32(new_kv))
	m.len = m.len + 1
}

// __map_get returns a pointer to the stored value for `key`, or `zero` if `key` is absent.
// CAT desugars `m[k]` reads to `*(&V(__map_get(&m, &k, &zero)))`.
fn __map_get(m &map, key &void, zero &void) &void {
	p :: __map_get_check(m, key)
	if p == nil {
		return zero
	}
	return p
}

// __map_exists returns whether `key` is present in the map.
// NOTE: CAT desugaring of `k in m`
fn __map_exists(m &map, key &void) bool {
	p :: __map_get_check(m, key)
	return p != nil
}

// __map_delete removes `key` from the map (no-op if absent).
fn __map_delete(m &map, key &void) {
	im :: __map_key_to_index(m, key)
	iml :: __map_meta_less(m, im.index, im.meta)
	index := iml.index
	meta := iml.meta
	for meta == __map_mget(m, index) {
		kv_index :: int(__map_mget(m, index + u32(1)))
		pkey :: __map_kv_key(m, kv_index)
		if __map_keys_eq(m, key, pkey) {
			for (__map_mget(m, index + u32(2)) >> u32(24)) > u32(1) {
				__map_mset(m, index, __map_mget(m, index + u32(2)) - u32(0x01000000))
				__map_mset(m, index + u32(1), __map_mget(m, index + u32(3)))
				index = index + u32(2)
			}
			m.len = m.len - 1
			__map_kv_delete_at(m, kv_index)
			__map_mset(m, index, u32(0))
			return
		}
		index = index + u32(2)
		meta = meta + u32(0x01000000)
	}
}

// delete removes `key` from the map (no-op if absent).
// NOTE: for calling it as a method in user code as `m.delete(key)`
pub fn (m &map) delete(key &void) {
	__map_delete(m, key)
}

// __map_free frees the map's `metas` and `key_values` buffers its allocator.
fn __map_free(m &map) {
	m.allocator.free(m.metas)
	m.key_values.allocator.free(m.key_values.keys)
	m.key_values.allocator.free(m.key_values.values)
	if m.key_values.all_deleted != nil {
		m.key_values.allocator.free(m.key_values.all_deleted)
	}
}

// free releases the map's memory.
// NOTE: for calling it as a method in user code as `m.free()`
pub fn (m &map) free() {
	__map_free(m)
}

// clone returns a clone of `m` allocated via `al` (or `context.@allocator`).
// TODO: currently needs compiler help. CAT types result as receiver's `#[K]V` (`infer.v`), not as `map`...
pub fn (m &map) clone(al mem.Allocator) map {
	alloc :: __pick_allocator(al, context.@allocator)
	metasize :: isize(u32(4) * (m.even_index + u32(2) + m.extra_metas))
	metas :: &u32(alloc.alloc(u64(metasize)))
	mem.memcpy(metas, m.metas, metasize)
	kv :: m.key_values
	keys :: alloc.alloc(u64(kv.cap * kv.key_bytes))
	values :: alloc.alloc(u64(kv.cap * kv.value_bytes))
	mem.memcpy(keys, kv.keys, isize(kv.cap * kv.key_bytes))
	mem.memcpy(values, kv.values, isize(kv.cap * kv.value_bytes))
	all_deleted := &u8(nil)
	if kv.all_deleted != nil {
		all_deleted = &u8(alloc.alloc(u64(kv.cap)))
		mem.memcpy(all_deleted, kv.all_deleted, isize(kv.cap))
	}
	return map{
		key_bytes:       m.key_bytes
		value_bytes:     m.value_bytes
		key_kind:        m.key_kind
		even_index:      m.even_index
		cached_hashbits: m.cached_hashbits
		shift:           m.shift
		key_values:      MapDenseArray{
			key_bytes:   kv.key_bytes
			value_bytes: kv.value_bytes
			cap:         kv.cap
			len:         kv.len
			deletes:     kv.deletes
			all_deleted: all_deleted
			keys:        keys
			values:      values
			allocator:   alloc
		}
		metas:           metas
		extra_metas:     m.extra_metas
		len:             m.len
		allocator:       alloc
	}
}

// clear clears the map without deallocating the allocated data.
pub fn (m &map) clear() {
	if m.key_values.all_deleted != nil {
		m.key_values.allocator.free(m.key_values.all_deleted)
		m.key_values.all_deleted = nil
	}
	mem.memset(m.key_values.keys, 0, isize(m.key_values.key_bytes * m.key_values.cap))
	mem.memset(m.metas, 0, isize(u32(4) * (m.even_index + u32(2) + m.extra_metas)))
	m.key_values.len = 0
	m.key_values.deletes = u32(0)
	m.even_index = u32(30) // init_capacity - 2
	m.cached_hashbits = 16
	m.shift = u64(5)
	m.len = 0
}
