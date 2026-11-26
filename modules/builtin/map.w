// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// __map_fmix64 returns `x` with its bits mixed (MurmurHash3's `fmix64`), a bijection.
fn __map_fmix64(x u64) u64 {
	h := x ^ (x >> u64(33))
	h = h * u64(0xff51afd7ed558ccd)
	h = h ^ (h >> u64(33))
	h = h * u64(0xc4ceb9fe1a85ec53)
	return h ^ (h >> u64(33))
}

// __map_hash_bytes returns the hash of the `len` bytes at `key`, 8 bytes per multiply.
// NOTE: only 64 bit multiplies, a 128 bit product is slow without compiler support
fn __map_hash_bytes(key &u8, len u64) u64 {
	k :: u64(0x9e3779b97f4a7c15)
	h := len * k
	if len >= u64(8) {
		i := u64(8)
		for i <= len {
			h = (((h << u64(5)) | (h >> u64(59))) ^ *(&u64(key + isize(i - u64(8))))) * k
			i = i + u64(8)
		}
		if i - u64(8) < len {
			// the last, overlapping, 8 bytes
			h = (((h << u64(5)) | (h >> u64(59))) ^ *(&u64(key + isize(len - u64(8))))) * k
		}
	} else if len >= u64(4) {
		v :: (u64(*(&u32(key))) << u64(32)) | u64(*(&u32(key + isize(len - u64(4)))))
		h = (h ^ v) * k
	} else if len > u64(0) {
		b0 :: u64(*(&u8(key)))
		b1 :: u64(*(&u8(key + isize(len >> u64(1)))))
		b2 :: u64(*(&u8(key + isize(len - u64(1)))))
		h = (h ^ ((b0 << u64(16)) | (b1 << u64(8)) | b2)) * k
	}
	// `__map_fmix64(h)`, inlined
	h = h ^ (h >> u64(33))
	h = h * u64(0xff51afd7ed558ccd)
	h = h ^ (h >> u64(33))
	h = h * u64(0xc4ceb9fe1a85ec53)
	return h ^ (h >> u64(33))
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

// __new_map_alloc builds an empty map that allocates via `allocator`.
// empty maps does not allocate anything until the first `__map_set` (`__map_ensure_buffers`).
// NOTE: declared before `__new_map` so script mode declaration order works.
fn __new_map_alloc(key_bytes int, value_bytes int, key_kind int, given mem.Allocator) map {
	init_capacity :: u32(32)
	allocator :: __pick_allocator(given, context.@allocator)
	return map{
		key_bytes:       key_bytes
		value_bytes:     value_bytes
		key_kind:        key_kind
		even_index:      init_capacity - u32(2)
		cached_hashbits: 16
		shift:           u64(5)
		key_values:      MapDenseArray{
			key_bytes:   key_bytes
			value_bytes: value_bytes
			allocator:   allocator
		}
		metas:           nil
		extra_metas:     u32(4)
		len:             0
		allocator:       allocator
	}
}

fn __map_ensure_buffers(m &map) {
	if m.metas != nil {
		return
	}
	alloc :: __pick_allocator(m.allocator, context.@allocator)
	m.allocator = alloc
	count :: m.even_index + u32(2) + m.extra_metas
	m.metas = &u32(alloc.alloc(u64(count * u32(4))))
	mem.memset(m.metas, 0, isize(count * u32(4)))
	m.key_values = __new_dense_array(m.key_bytes, m.value_bytes, alloc)
}

// __new_map builds an empty map using `context.@allocator`.
// CAT desugars `#{...}` / `#[K]V{}` to this + `.set` calls.
fn __new_map(key_bytes int, value_bytes int, key_kind int) map {
	return __new_map_alloc(key_bytes, value_bytes, key_kind, context.@allocator)
}

// Internal helpers are functions (not methods) taking `m &map`, just like `array.w`.

@[inline]
fn __map_mget(m &map, i u32) u32 {
	return *(m.metas + isize(i) * isize(4))
}

@[inline]
fn __map_mset(m &map, i u32, v u32) {
	*(m.metas + isize(i) * isize(4)) = v
}

@[inline]
fn __map_kv_key(m &map, i int) &void {
	return m.key_values.keys + isize(i) * isize(m.key_values.key_bytes)
}

@[inline]
fn __map_kv_value(m &map, i int) &void {
	return m.key_values.values + isize(i) * isize(m.key_values.value_bytes)
}

// NOTE: helper for CAT desugaring of `for k, v in m` (`0..__map_kv_len(&m)`)
@[inline]
fn __map_kv_len(m &map) int {
	return m.key_values.len
}

@[inline]
fn __map_kv_has_index(m &map, i int) bool {
	return m.key_values.deletes == u32(0) || *(m.key_values.all_deleted + isize(i)) == u8(0)
}

fn __map_hash(m &map, pkey &void) u64 {
	if m.key_kind == 1 {
		sp :: &string(pkey)
		return __map_hash_bytes(sp.str, u64(sp.len))
	}
	if m.key_bytes == 8 {
		return __map_fmix64(*(&u64(pkey)))
	}
	if m.key_bytes == 4 {
		return __map_fmix64(u64(*(&u32(pkey))))
	}
	if m.key_bytes == 2 {
		return __map_fmix64(u64(*(&u16(pkey))))
	}
	return __map_fmix64(u64(*(&u8(pkey))))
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
	if m.key_bytes == 8 {
		return *(&u64(a)) == *(&u64(b))
	}
	if m.key_bytes == 4 {
		return *(&u32(a)) == *(&u32(b))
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

// __map_kv_expand reserves one more key-value in `key_values` and returns its index.
fn __map_kv_expand(m &map) int {
	if m.key_values.cap == m.key_values.len {
		old_cap :: m.key_values.cap
		// NOTE: __map_kv_expand does `cap` * 2 when it grows, where V's implementation grow by 1/8 with `realloc` ...
		m.key_values.cap = m.key_values.cap * 2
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

fn __map_kv_delete_at(m &map, i int) {
	if m.key_values.deletes == u32(0) {
		m.key_values.all_deleted = &u8(m.key_values.allocator.alloc(u64(m.key_values.cap)))
		mem.memset(m.key_values.all_deleted, 0, isize(m.key_values.cap))
	}
	m.key_values.deletes = m.key_values.deletes + u32(1)
	*(m.key_values.all_deleted + isize(i)) = u8(1)
}

// __map_kv_compact compacts valid (not deleted) key values so they are in order at the front of `key_values` then it cut/shrink `key_values` to fit.
// NOTE: this function NOT safe to call in loops that mutate the map via set, delete etc. and must be called *outside* any loops *after* map modification
// a user facing function `map.compact` is exposed for needed map control purposes - but currently it looks impossible to be able to solve this auto-magically in e.g. the CAT? ... :(
fn __map_kv_compact(m &map) {
	count := 0
	i := 0
	for i < m.key_values.len {
		if __map_kv_has_index(m, i) {
			if count != i {
				mem.memcpy(__map_kv_key(m, count), __map_kv_key(m, i), isize(m.key_values.key_bytes))
				mem.memcpy(__map_kv_value(m, count), __map_kv_value(m, i), isize(m.key_values.value_bytes))
			}
			count = count + 1
		}
		i = i + 1
	}
	m.key_values.deletes = u32(0)
	m.key_values.allocator.free(m.key_values.all_deleted)
	m.key_values.all_deleted = nil
	m.key_values.len = count
	m.key_values.cap = if count < 8 { 8 } else { count }
	// shrink via alloc+copy+free (arena-safe, like `__map_kv_expand`)
	new_keys :: m.key_values.allocator.alloc(u64(m.key_values.key_bytes * m.key_values.cap))
	mem.memcpy(new_keys, m.key_values.keys, isize(m.key_values.key_bytes * count))
	m.key_values.allocator.free(m.key_values.keys)
	m.key_values.keys = new_keys
	new_values :: m.key_values.allocator.alloc(u64(m.key_values.value_bytes * m.key_values.cap))
	mem.memcpy(new_values, m.key_values.values, isize(m.key_values.value_bytes * count))
	m.key_values.allocator.free(m.key_values.values)
	m.key_values.values = new_values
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
		return nil // an empty map allocates nothing (`__new_map_alloc`)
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
	__map_ensure_buffers(m)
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

// __map_allocator returns the allocator `m` allocates with.
// NOTE: CAT desugar helper for `m[k]`
fn __map_allocator(m &map) mem.Allocator {
	return m.allocator
}

// __map_exists returns whether `key` is present in the map.
// NOTE: CAT desugaring of `k in m`
@[inline]
fn __map_exists(m &map, key &void) bool {
	p :: __map_get_check(m, key)
	return p != nil
}

// __map_delete removes `key` from the map (no-op if absent).
fn __map_delete(m &map, key &void) {
	if m.metas == nil {
		return
	}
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
@[inline]
pub fn (m &map) delete(key &void) {
	__map_delete(m, key)
}

fn __map_free(m &map) {
	if m.metas == nil {
		return
	}
	m.allocator.free(m.metas)
	m.key_values.allocator.free(m.key_values.keys)
	m.key_values.allocator.free(m.key_values.values)
	if m.key_values.all_deleted != nil {
		m.key_values.allocator.free(m.key_values.all_deleted)
	}
	m.metas = nil
	m.key_values = MapDenseArray{
		key_bytes:   m.key_bytes
		value_bytes: m.value_bytes
		allocator:   m.key_values.allocator
	}
	m.len = 0
}

// free releases the map's memory.
// NOTE: for calling it as a method in user code as `m.free()`
pub fn (m &map) free() {
	__map_free(m)
}

// move returns `m` and leaves `m` empty with its allocator.
pub fn (m &map) move() map {
	moved :: *m
	*m = __new_map_alloc(m.key_bytes, m.value_bytes, m.key_kind, m.allocator)
	return moved
}

// clone returns a clone of `m` allocated via `al` (or `context.@allocator`).
// TODO: currently needs compiler help. CAT types result as receiver's `#[K]V` (`infer.v`), not as `map`...
pub fn (m &map) clone(al mem.Allocator) map {
	alloc :: __pick_allocator(al, context.@allocator)
	if m.metas == nil {
		return __new_map_alloc(m.key_bytes, m.value_bytes, m.key_kind, alloc)
	}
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

// compact frees the memory of deleted keys and values.
// NOTE: this function NOT safe to call in loops that mutate the map via set, delete etc. and must be called *outside* any loops *after* map modification
// compact is exposed for needed map control purposes - but currently it looks impossible to be able to solve this auto-magically in e.g. the CAT? ... :(
pub fn (m &map) compact() {
	if m.metas == nil || m.key_values.deletes == u32(0) {
		return
	}
	__map_kv_compact(m)
	__map_rehash(m)
}

// clear clears the map without deallocating the allocated data.
// NOTE: this function NOT safe to call in loops that mutate the map via set, delete etc. and must be called *outside* any loops *after* map modification
pub fn (m &map) clear() {
	if m.metas == nil {
		return
	}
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
