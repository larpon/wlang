// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A (pure) W module for reading and writing unsigned integers of `[]u8` as little or big endian.
//
// `Writer` and `Reader` append and read bytes and integers in sequence. Useful for reading and writing of binary formats.
//
// Example:
// ```w
// $import encoding.binary
//
// fn main() {
//   b := []u8{len: 4}
//   binary.write_be_u32(b, 0, u32(0xcafebabe))
//   println('${binary.read_be_u16(b, 2)}') // 47806
// }
// ```

// read_le_u16 returns the little endian `u16` at `i`.
@[inline]
pub fn read_le_u16(b []u8, i int) u16 {
	return u16(b[i]) | (u16(b[i + 1]) << u16(8))
}

// read_be_u16 returns the big endian `u16` at `i`.
@[inline]
pub fn read_be_u16(b []u8, i int) u16 {
	return (u16(b[i]) << u16(8)) | u16(b[i + 1])
}

// read_le_u32 returns the little endian `u32` at `i`.
@[inline]
pub fn read_le_u32(b []u8, i int) u32 {
	return u32(b[i]) | (u32(b[i + 1]) << u32(8)) | (u32(b[i + 2]) << u32(16)) | (u32(b[i + 3]) << u32(24))
}

// read_be_u32 returns the big endian `u32` at `i`.
@[inline]
pub fn read_be_u32(b []u8, i int) u32 {
	return (u32(b[i]) << u32(24)) | (u32(b[i + 1]) << u32(16)) | (u32(b[i + 2]) << u32(8)) | u32(b[i + 3])
}

// read_le_u64 returns the little endian `u64` at `i`.
pub fn read_le_u64(b []u8, i int) u64 {
	return u64(read_le_u32(b, i)) | (u64(read_le_u32(b, i + 4)) << u64(32))
}

// read_be_u64 returns the big endian `u64` at `i`.
pub fn read_be_u64(b []u8, i int) u64 {
	return (u64(read_be_u32(b, i)) << u64(32)) | u64(read_be_u32(b, i + 4))
}

// write_le_u16 writes `v` little endian at `i`.
@[inline]
pub fn write_le_u16(b &[]u8, i int, v u16) {
	b[i] = u8(v)
	b[i + 1] = u8(v >> u16(8))
}

// write_be_u16 writes `v` big endian at `i`.
@[inline]
pub fn write_be_u16(b &[]u8, i int, v u16) {
	b[i] = u8(v >> u16(8))
	b[i + 1] = u8(v)
}

// write_le_u32 writes `v` little endian at `i`.
pub fn write_le_u32(b &[]u8, i int, v u32) {
	b[i] = u8(v)
	b[i + 1] = u8(v >> u32(8))
	b[i + 2] = u8(v >> u32(16))
	b[i + 3] = u8(v >> u32(24))
}

// write_be_u32 writes `v` big endian at `i`.
pub fn write_be_u32(b &[]u8, i int, v u32) {
	b[i] = u8(v >> u32(24))
	b[i + 1] = u8(v >> u32(16))
	b[i + 2] = u8(v >> u32(8))
	b[i + 3] = u8(v)
}

// write_le_u64 writes `v` little endian at `i`.
pub fn write_le_u64(b &[]u8, i int, v u64) {
	write_le_u32(b, i, u32(v & u64(0xFFFFFFFF)))
	write_le_u32(b, i + 4, u32(v >> u64(32)))
}

// write_be_u64 writes `v` big endian at `i`.
pub fn write_be_u64(b &[]u8, i int, v u64) {
	write_be_u32(b, i, u32(v >> u64(32)))
	write_be_u32(b, i + 4, u32(v & u64(0xFFFFFFFF)))
}

// read_le_u16_ptr returns the little endian `u16` at `i`.
@[inline]
pub fn read_le_u16_ptr(p &u8, i int) u16 {
	return u16(p[i]) | (u16(p[i + 1]) << u16(8))
}

// read_be_u16_ptr returns the big endian `u16` at `i`.
@[inline]
pub fn read_be_u16_ptr(p &u8, i int) u16 {
	return (u16(p[i]) << u16(8)) | u16(p[i + 1])
}

// read_le_u32_ptr returns the little endian `u32` at `i`.
@[inline]
pub fn read_le_u32_ptr(p &u8, i int) u32 {
	return u32(p[i]) | (u32(p[i + 1]) << u32(8)) | (u32(p[i + 2]) << u32(16)) | (u32(p[i + 3]) << u32(24))
}

// read_be_u32_ptr returns the big endian `u32` at `i`.
@[inline]
pub fn read_be_u32_ptr(p &u8, i int) u32 {
	return (u32(p[i]) << u32(24)) | (u32(p[i + 1]) << u32(16)) | (u32(p[i + 2]) << u32(8)) | u32(p[i + 3])
}

// read_le_u64_ptr returns the little endian `u64` at `i`.
pub fn read_le_u64_ptr(p &u8, i int) u64 {
	return u64(read_le_u32_ptr(p, i)) | (u64(read_le_u32_ptr(p, i + 4)) << u64(32))
}

// read_be_u64_ptr returns the big endian `u64` at `i`.
pub fn read_be_u64_ptr(p &u8, i int) u64 {
	return (u64(read_be_u32_ptr(p, i)) << u64(32)) | u64(read_be_u32_ptr(p, i + 4))
}

// write_le_u16_ptr writes `v` little endian at `i`.
@[inline]
pub fn write_le_u16_ptr(p &u8, i int, v u16) {
	p[i] = u8(v)
	p[i + 1] = u8(v >> u16(8))
}

// write_be_u16_ptr writes `v` big endian at `i`.
@[inline]
pub fn write_be_u16_ptr(p &u8, i int, v u16) {
	p[i] = u8(v >> u16(8))
	p[i + 1] = u8(v)
}

// write_le_u32_ptr writes `v` little endian at `i`.
pub fn write_le_u32_ptr(p &u8, i int, v u32) {
	p[i] = u8(v)
	p[i + 1] = u8(v >> u32(8))
	p[i + 2] = u8(v >> u32(16))
	p[i + 3] = u8(v >> u32(24))
}

// write_be_u32_ptr writes `v` big endian at `i`.
pub fn write_be_u32_ptr(p &u8, i int, v u32) {
	p[i] = u8(v >> u32(24))
	p[i + 1] = u8(v >> u32(16))
	p[i + 2] = u8(v >> u32(8))
	p[i + 3] = u8(v)
}

// write_le_u64_ptr writes `v` little endian at `i`.
pub fn write_le_u64_ptr(p &u8, i int, v u64) {
	write_le_u32_ptr(p, i, u32(v & u64(0xFFFFFFFF)))
	write_le_u32_ptr(p, i + 4, u32(v >> u64(32)))
}

// write_be_u64_ptr writes `v` big endian at `i`.
pub fn write_be_u64_ptr(p &u8, i int, v u64) {
	write_be_u32_ptr(p, i, u32(v >> u64(32)))
	write_be_u32_ptr(p, i + 4, u32(v & u64(0xFFFFFFFF)))
}

$load './buffer.w'
