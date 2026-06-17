// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module w

pub struct Pos {
pub:
	input_id InputId // compilation file index
	index    int     // index in the source code buffer
	len      int     // the length from index
	col      int     // column in the source code
	line     int     // line number in the source code
}

pub fn (p Pos) str() string {
	return p.flat()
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
	len := to.index + to.len - p.index
	return Pos{
		...p
		len: len
	}
}

// pub fn (p Pos) adjust(amount i16) Pos {
// 	return Pos{
// 		...p
// 		index: p.index + amount
// 	}
// }

pub fn (p Pos) flat() string {
	return '${@MOD}.Pos{ input_id: ${p.input_id}, index: ${p.index}, len: ${p.len}, col: ${p.col}, line: ${p.line} }'
}
