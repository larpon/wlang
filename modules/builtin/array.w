// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

// TODO: Private internal structure should only exist as a type in user-space.
// for `a := []int{}; b := [1,2,3]`, `a` and `b` are instances of `array`.
struct array {
  data      &void = nil
  len       int   = 0
  cap       int   = 0
  elem_size int   = 0
}

// TODO: Private function, should never reach user-space
fn __new_array(len int, cap int, elem_size int) array {
  return array{
    data:      mem.malloc(cap * elem_size)
    len:       len
    cap:       cap
    elem_size: elem_size
  }
}

