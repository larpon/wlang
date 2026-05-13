// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// TODO: Private internal structure should only exist as a type in user-space.
// for `a := []int{}; b := [1,2,3]`, `a` and `b` are instances of `array`.
struct array {
  data      &void // = nil
  len       int   // = 0
  cap       int   // = 0
  elem_size int   // = 0
}

// TODO: Private functions prefixed with "__", should never reach user-space
// NOTE: Used as desugar call in CAT for `arr[i] = val`.
fn __new_array(mylen int, mycap int, elem_size int) array {
  actual_cap := if mycap < mylen { mylen } else { mycap }
  return array{
    data:      mem.gc_malloc(actual_cap * elem_size)
    len:       mylen
    cap:       actual_cap
    // NOTE: Should be private:
    elem_size: elem_size
  }
}

fn __array_get_unsafe(a &array, i int) &void {
	return a.data + i * a.elem_size
}

fn __array_set_unsafe(a &array, i int, val &void) {
	mem.memcpy(a.data + a.elem_size * i, val, a.elem_size)
}

fn __array_ensure_cap(a &array, required int) {
	if required <= a.cap {
		return
	}
	new_cap := if a.cap > 0 { a.cap } else { 2 }
	for required > new_cap {
		new_cap = new_cap * 2
	}
	new_data := mem.gc_malloc(new_cap * a.elem_size)
	if a.data != nil {
		mem.memcpy(new_data, a.data, a.len * a.elem_size)
		mem.gc_free(a.data)
	}
	a.data = new_data
	a.cap = new_cap
}

// push appends a value to the end of the array.
// NOTE: Used as desugar call in CAT for `arr << val`.
fn (a &array) push(val &void) {
	__array_ensure_cap(a, a.len + 1)
	__array_set_unsafe(a, a.len, val)
	a.len = a.len + 1
}

// set sets the `array` element at index `i` to `val`.
// NOTE: Used as desugar call in CAT for `arr[i] = val`.
// TODO: should not be public
fn (a &array) set(i int, val &void) {
	if i < 0 || i >= a.len {
		println('array.set: index out of range')
		exit(1)
	}
	__array_set_unsafe(a, i, val)
}

// insert inserts a value in the array at index `i` and increases
// the index of subsequent elements by 1.
fn (a &array) insert(i int, val &void) {
	if i < 0 || i > a.len {
		println('array.insert: index out of range')
		exit(1)
	}
	__array_ensure_cap(a, a.len + 1)
	if i < a.len {
		mem.memmove(__array_get_unsafe(a, i + 1), __array_get_unsafe(a, i), (a.len - i) * a.elem_size)
	}
	__array_set_unsafe(a, i, val)
	a.len = a.len + 1
}

// delete removes the element at index `i` and shifts subsequent elements left.
fn (a &array) delete(i int) {
	if i < 0 || i >= a.len {
		println('array.delete: index out of range')
		exit(1)
	}
	if i < a.len - 1 {
		mem.memmove(__array_get_unsafe(a, i), __array_get_unsafe(a, i + 1), (a.len - i - 1) * a.elem_size)
	}
	a.len = a.len - 1
}

// pop removes and returns the last element of the array.
fn (a &array) pop() &void {
	if a.len == 0 {
		println('array.pop: array is empty')
		exit(1)
	}
	a.len = a.len - 1
	return __array_get_unsafe(a, a.len)
}
