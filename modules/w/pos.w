// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem

pub struct Pos {
	input_id InputId // compilation file index
	index    int // index in the source code buffer
	len      int // the length from index
	col      int // column in the source code
	line     int // line number in the source code
}

pub fn (p Pos) str(a mem.Allocator) string {
	return p.flat(a)
}

// is_after returns `true` if `p` is in a later input than `other`, or after it in the same input.
pub fn (p Pos) is_after(other Pos) bool {
	return p.input_id > other.input_id || (p.input_id == other.input_id && p.index > other.index)
}

// with_len returns a copy of `p` with length adjusted to `len`.
pub fn (p Pos) with_len(len int) Pos {
	return Pos{
		...p
		len: len
	}
}

pub fn (p Pos) extend(to Pos) Pos {
	// len := to.index - p.index + 1
	len :: to.index + to.len - p.index
	return Pos{
		...p
		len: len
	}
}

// fn (p Pos) adjust(amount i16) Pos {
// 	return Pos{
// 		...p
// 		index: p.index + amount
// 	}
// }

pub fn (p Pos) flat(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	return 'w.Pos{ input_id: ${p.input_id}, index: ${p.index}, len: ${p.len}, col: ${p.col}, line: ${p.line} }'.clone(alloc)
}
