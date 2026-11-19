// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$load './decoder.w'
$load './encoder.w'

pub c_signature :: [8]u8{137, 80, 78, 71, 13, 10, 26, 10} // first 8 bytes of all PNG files

enum Chunk as u32 {
	ihdr = 0x49484452 // `IHDR`
	plte = 0x504C5445 // `PLTE`
	idat = 0x49444154 // `IDAT`
	iend = 0x49454E44 // `IEND`
	trns = 0x74524E53 // `tRNS`
}

fn chunk_of(kind u32) ?Chunk {
	// TODO: W should error on these u32(..) casts, they are not needed since Chunk is "as u32"??
	if kind == u32(Chunk.ihdr) || kind == u32(Chunk.plte) || kind == u32(Chunk.idat) || kind == u32(Chunk.iend)
		|| kind == u32(Chunk.trns) {
		return Chunk(kind)
	}
	return none
}

enum ColorType as u8 {
	gray       = 0 // gray pixels
	rgb        = 2 // RGB pixels
	palette    = 3 // palette index pixels
	gray_alpha = 4 // gray and alpha pixels
	rgba       = 6 // RGBA pixels
}

fn color_type_of(value u8) ?ColorType {
	if value == 0 || value == 2 || value == 3 || value == 4 || value == 6 {
		return ColorType(value)
	}
	return none
}

fn (c ColorType) channel_count() int {
	return match c {
		.gray, .palette { 1 }
		.gray_alpha { 2 }
		.rgb { 3 }
		.rgba { 4 }
	}
}

@[inline]
fn paeth(left int, up int, upleft int) int {
	guess :: left + up - upleft
	to_left := guess - left
	to_up := guess - up
	to_upleft := guess - upleft
	if to_left < 0 {
		to_left = -to_left
	}
	if to_up < 0 {
		to_up = -to_up
	}
	if to_upleft < 0 {
		to_upleft = -to_upleft
	}
	if to_left <= to_up && to_left <= to_upleft {
		return left
	}
	if to_up <= to_upleft {
		return up
	}
	return upleft
}

// predict predicts the byte value of PNG filter type `filter` from neighbors `left`, `up` and `upleft`.
fn predict(filter int, left int, up int, upleft int) int {
	if filter == 1 {
		return left
	}
	if filter == 2 {
		return up
	}
	if filter == 3 {
		return (left + up) / 2
	}
	if filter == 4 {
		return paeth(left, up, upleft)
	}
	return 0
}
