// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// TODO: Private internal structure should only exist as a type in user-space.
// For `a := []int{}; b := [1,2,3]`, `a` and `b` are instances of `array`.
pub struct array {
	data      &void // = nil
	len       int // = 0
	cap       int // = 0
	elem_size int // = 0  native (C-ABI) byte size of one element

	// TODO: `elem_type` should be private AND is currently only makes things easier for the VM it should probably be
	// `$if`ed to only be included when compiled/running on the VM? (memory layout related)
	elem_type int // elem_type is the `w.Type` enum value (used for primitive element sizing). `0` = `w.Type.unknown`

	// TODO: should not be able to be changed after init...
	allocator mem.Allocator // sat by `__new_array` / `__new_array_init_alloc`
}

// TODO: Private functions prefixed with "__", should never reach user-space
// NOTE: Used as desugar call in CAT for `arr[i] = val`.
fn __new_array(mylen int, mycap int, elem_size int, elem_type int) array {
	actual_cap := if mycap < mylen { mylen } else { mycap }
	alloc_at_create :: context.@allocator
	return array{
		data:      if actual_cap > 0 { alloc_at_create.alloc(u64(actual_cap) * u64(elem_size)) } else { nil }
		len:       mylen
		cap:       actual_cap

		// NOTE: Should be private:
		elem_size: elem_size
		elem_type: elem_type
		allocator: alloc_at_create
	}
}

// __new_array_init allocates an array of `mycap` elements (at least `mylen`) via `context.@allocator`
// and fills the first `mylen` slots with the value pointed to by `init`.
// NOTE: Used as desugar call in CAT for `[]Type{len:, cap:, init:}`.
fn __new_array_init(mylen int, mycap int, elem_size int, elem_type int, init &void) array {
	a := __new_array(mylen, mycap, elem_size, elem_type)
	__array_fill(&a, mylen, init)
	return a
}

fn __array_fill(a &array, mylen int, init &void) {
	if mylen <= 0 || a.data == nil {
		return
	}
	__array_set_unsafe(a, 0, init)
	filled := 1
	for filled < mylen {
		n := filled
		if n > mylen - filled {
			n = mylen - filled
		}
		mem.memcpy(a.data + isize(a.elem_size) * isize(filled), a.data, isize(a.elem_size) * isize(n))
		filled = filled + n
	}
}

// __new_array_init_alloc is `__new_array_init` but allocates via `allocator` instead of `context.@allocator`.
// NOTE: Used as desugar call in CAT for `[]Type{len:, cap:, init:, @allocator:}`.
fn __new_array_init_alloc(mylen int, mycap int, elem_size int, elem_type int, init &void, given mem.Allocator) array {
	actual_cap := if mycap < mylen { mylen } else { mycap }
	allocator :: __pick_allocator(given, context.@allocator)
	a := array{
		data:      if actual_cap > 0 { allocator.alloc(u64(actual_cap) * u64(elem_size)) } else { nil }
		len:       mylen
		cap:       actual_cap
		elem_size: elem_size
		elem_type: elem_type
		allocator: allocator
	}
	__array_fill(&a, mylen, init)
	return a
}

@[inline]
fn __array_get_unsafe(a &array, i int) &void {
	return a.data + isize(i) * isize(a.elem_size)
}

@[inline]
fn __array_set_unsafe(a &array, i int, val &void) {
	dst := a.data + isize(a.elem_size) * isize(i)
	// the common element sizes without a call, word copies only between aligned addresses
	addr_bits := usize(dst) | usize(val)
	if a.elem_size == 1 {
		*(&u8(dst)) = *(&u8(val))
	} else if a.elem_size == 4 && addr_bits % 4 == 0 {
		*(&u32(dst)) = *(&u32(val))
	} else if addr_bits % 8 == 0 && a.elem_size == 8 {
		*(&u64(dst)) = *(&u64(val))
	} else if addr_bits % 8 == 0 && a.elem_size == 16 {
		*(&u64(dst)) = *(&u64(val))
		*(&u64(dst + 8)) = *(&u64(val + 8))
	} else if addr_bits % 8 == 0 && a.elem_size <= 64 && a.elem_size % 8 == 0 {
		for off := 0; off < a.elem_size; off += 8 {
			*(&u64(dst + off)) = *(&u64(val + off))
		}
	} else {
		mem.memcpy(dst, val, isize(a.elem_size))
	}
}

// __array_exists returns `true` if the value at `pelem` matches an element of `a`.
// `elem_kind` mirrors `map.key_kind`: `1` = string elements, else raw `elem_size` byte compare.
// NOTE: Used as desugar call in CAT for `x in <dynamic array>` / `x !in <dynamic array>`.
fn __array_exists(a &array, pelem &void, elem_kind int) bool {
	p := a.data
	if elem_kind == 1 {
		sb :: &string(pelem)
		for i := 0; i < a.len; i++ {
			sa :: &string(p)
			if sa.len == sb.len && mem.memcmp(sa.str, sb.str, isize(sa.len)) == 0 {
				return true
			}
			p += a.elem_size
		}
		return false
	}
	for i := 0; i < a.len; i++ {
		if mem.memcmp(p, pelem, isize(a.elem_size)) == 0 {
			return true
		}
		p += a.elem_size
	}
	return false
}

// __array_try_ensure_cap grows `a` to at least `required` elements, at least doubling its `cap`.
// __array_try_ensure_cap returns `false` and leaves `a` as is if the allocator returns no memory.
fn __array_try_ensure_cap(a &array, required int) bool {
	if required <= a.cap {
		return true
	}
	new_cap := if a.cap > 0 { a.cap } else { 2 }
	for required > new_cap {
		if new_cap > 0x3FFF_FFFF {
			new_cap = required // doubling would overflow `int`
			break
		}
		new_cap = new_cap * 2
	}
	// Grow using the allocator that produced `a.data`.
	new_data := a.allocator.alloc(u64(new_cap) * u64(a.elem_size))
	if new_data == nil {
		return false
	}
	if a.data != nil {
		mem.memcpy(new_data, a.data, isize(a.len) * isize(a.elem_size))
		a.allocator.free(a.data)
	}
	a.data = new_data
	a.cap = new_cap
	return true
}

fn __array_ensure_cap(a &array, required int) {
	if !__array_try_ensure_cap(a, required) {
		panic('array: out of memory')
	}
}

// ensure_cap increases the `cap` of the array to `required`, if needed.
// ensure_cap panics if the allocator returns no memory.
@[inline]
pub fn (a &array) ensure_cap(required int) {
	__array_ensure_cap(a, required)
}

// try_ensure_cap increases the `cap` of the array to `required`, if needed.
// try_ensure_cap returns `false` and leaves the array as is if the allocator returns no memory.
@[inline]
pub fn (a &array) try_ensure_cap(required int) bool {
	return __array_try_ensure_cap(a, required)
}

// __push appends a value to the end of the array.
// NOTE: Used as desugar call in CAT for `arr << val`.
@[inline]
fn (a &array) __push(val &void) {
	if a.len >= a.cap {
		__array_ensure_cap(a, a.len + 1)
	}
	__array_set_unsafe(a, a.len, val)
	a.len = a.len + 1
}

// __set sets the `array` element at index `i` to `val`.
// NOTE: Used as desugar call in CAT for `arr[i] = val`.
// TODO: should not be public
fn (a &array) __set(i int, val &void) {
	$if !@d.no_bounds_checking {
		if i < 0 || i >= a.len {
			panic('array.__set: index out of range')
		}
	}
	__array_set_unsafe(a, i, val)
}

// __fixed_index returns `i` if it is an index of a `[len]T`, it panics otherwise.
// NOTE: Used as desugar call in CAT for `f[i]` of a fixed array `f` (`rewrite_fixed_array_indexes`).
fn __fixed_index(i i64, len i64) i64 {
	if i < 0 || i >= len {
		panic('fixed array index ${i} out of range 0..${len}')
	}
	return i
}

// insert inserts a value in the array at index `i` and increases
// the index of subsequent elements by 1.
pub fn (a &array) insert(i int, val &void) {
	$if !@d.no_bounds_checking {
		if i < 0 || i > a.len {
			panic('array.insert: index out of range')
		}
	}
	__array_ensure_cap(a, a.len + 1)
	if i < a.len {
		mem.memmove(__array_get_unsafe(a, i + 1), __array_get_unsafe(a, i), isize(a.len - i) * isize(a.elem_size))
	}
	__array_set_unsafe(a, i, val)
	a.len = a.len + 1
}

// delete removes the element at index `i` and shifts subsequent elements left.
pub fn (a &array) delete(i int) {
	$if !@d.no_bounds_checking {
		if i < 0 || i >= a.len {
			panic('array.delete: index out of range')
		}
	}
	if i < a.len - 1 {
		mem.memmove(__array_get_unsafe(a, i), __array_get_unsafe(a, i + 1), isize(a.len - i - 1) * isize(a.elem_size))
	}
	a.len = a.len - 1
}

// delete_many removes `size` elements starting at index `i` and shifts subsequent elements left.
pub fn (a &array) delete_many(i int, size int) {
	$if !@d.no_bounds_checking {
		if i < 0 || size < 0 || i + size > a.len {
			panic('array.delete_many: index out of range')
		}
	}
	if i + size < a.len {
		mem.memmove(__array_get_unsafe(a, i), __array_get_unsafe(a, i + size), isize(a.len - i - size) * isize(a.elem_size))
	}
	a.len = a.len - size
}

// pop removes and returns the last element of the array.
pub fn (a &array) pop() &void {
	$if !@d.no_bounds_checking {
		if a.len == 0 {
			panic('array.pop: array is empty')
		}
	}
	a.len = a.len - 1
	return __array_get_unsafe(a, a.len)
}

pub fn (a &array) free() {
	if a.data != nil {
		a.allocator.free(a.data)
		a.data = nil
	}
	a.len = 0
	a.cap = 0
}

// move returns the header of `a` and leaves `a` empty with its allocator.
pub fn (a &array) move() array {
	moved :: *a
	a.data = nil
	a.len = 0
	a.cap = 0
	return moved
}

// clear clears the array without deallocating the allocated data.
@[inline]
pub fn (a &array) clear() {
	a.len = 0
}

// trim trims the array length to `index` without modifying the allocated data.
// If `index` is greater than `len` nothing will be changed.
// Example: `a := [1,2,3,4]; a.trim(3); assert a.len == 3`
@[inline]
pub fn (a &array) trim(index int) {
	if index < a.len {
		a.len = index
	}
}

// reverse_in_place reverses the order of the elements of `a` without allocating.
// Example: `a := [1, 2, 3]; a.reverse_in_place(); assert a == [3, 2, 1]`
pub fn (a &array) reverse_in_place() {
	for i := 0; i < a.len / 2; i++ {
		x := &u8(__array_get_unsafe(a, i))
		y := &u8(__array_get_unsafe(a, a.len - 1 - i))
		for b := 0; b < a.elem_size; b++ {
			tmp :: x[b]
			x[b] = y[b]
			y[b] = tmp
		}
	}
}

// clone returns a clone of `a` allocated via `al` (or `context.@allocator`).
// NOTE: needs compiler help: CAT type the result as the receiver's `[]T` (`cat/infer.v`), not as `array`
pub fn (a &array) clone(al mem.Allocator) array {
	alloc :: __pick_allocator(al, context.@allocator)
	bytes :: isize(a.len) * isize(a.elem_size)
	res :: array{
		data:      if a.len > 0 { alloc.alloc(u64(bytes)) } else { nil }
		len:       a.len
		cap:       a.len
		elem_size: a.elem_size
		elem_type: a.elem_type
		allocator: alloc
	}
	if a.len > 0 && a.data != nil {
		mem.memcpy(res.data, a.data, bytes)
	}
	return res
}

// slice_view returns the elements between `from` and `to` (*excluding* `to`) of `a`.
// NOTE: the returned data is a *view* ("borrowed") so it shares the memory of `a`.
// TODO: make sure it is never mutated via `<<`/`insert` or `free()` ...
// NOTE: needs compiler/CAT help for typing the return `[]T` (`cat/infer.v`) not as `array`...
pub fn (a &array) slice_view(from int, to int) array {
	$if !@d.no_bounds_checking {
		if from < 0 || to < from || to > a.len {
			panic('array.slice_view: index out of range')
		}
	}
	return array{
		data:      if to > from { __array_get_unsafe(a, from) } else { nil }
		len:       to - from
		cap:       to - from
		elem_size: a.elem_size
		elem_type: a.elem_type
		allocator: a.allocator
	}
}

// slice_clone returns a clone of the elements between `from` and `to` (*excluding* `to`) of `a`.
// The returned array is allocated via `al` or `context.@allocator`.
// NOTE: needs compiler/CAT help for typing the return `[]T` (`cat/infer.v`) not as `array`...
pub fn (a &array) slice_clone(from int, to int, al mem.Allocator) array {
	view :: a.slice_view(from, to)
	return view.clone(al)
}
