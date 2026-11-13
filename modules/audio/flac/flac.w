// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `flac` module reads and writes FLAC (Free Lossless Audio Codec) streams.
//
// ```w
// r := io.new_reader_from_bytes(bytes)!
// d := flac.new_decoder(r, context.@allocator)!
// n := d.read_f32(dst, 1024)
// d.free()
// ```

$load './bits.w'
$load './decoder.w'
$load './encoder.w'

c_max_channels :: 8 // max channel count of a FLAC stream
c_max_lpc_order :: 32 // max LPC order of a subframe
c_max_fixed_order :: 4 // max fixed predictor order of a subframe
c_streaminfo_len :: 34 // size of STREAMINFO metadata block
c_crc8_table :: $run make_crc8_table() // CRC-8 lookup table of polynomial `0x07`
c_crc16_table :: $run make_crc16_table() // CRC-16 lookup table of polynomial `0x8005`

// Info describes a FLAC stream.
pub struct Info {
	channels    int
	sample_rate int
	pcm_frames  i64 // `-1` if unknown
	bits        int // bits per sample
	bitrate     int // `0` if unknown
}

// is_flac returns `true` if the `n` bytes at `head` start a FLAC stream. An ID3v2 tag can come first.
pub fn is_flac(head &u8, n int) bool {
	off := id3_len(head, n)
	if off < 0 {
		return false
	}
	return off + 4 <= n && head[off] == `f` && head[off + 1] == `L` && head[off + 2] == `a` && head[off + 3] == `C`
}

// id3_len returns size of the ID3v2 tag at `head`, `0` if there is no tag, or `-1` if `n` bytes are too few.
fn id3_len(head &u8, n int) int {
	if n < 3 || head[0] != `I` || head[1] != `D` || head[2] != `3` {
		return 0
	}
	if n < 10 {
		return -1
	}
	size :: int(head[6] & 0x7F) << 21 | int(head[7] & 0x7F) << 14 | int(head[8] & 0x7F) << 7 | int(head[9] & 0x7F)
	footer :: if head[5] & 0x10 != 0 { 10 } else { 0 }
	return 10 + size + footer
}

fn make_crc8_table() [256]u8 {
	table := [256]u8{}
	for i in 0..256 {
		crc := u8(i)
		for _ in 0..8 {
			crc = if crc & 0x80 != 0 { (crc << 1) ^ u8(0x07) } else { crc << 1 }
		}
		table[i] = crc
	}
	return table
}

fn make_crc16_table() [256]u16 {
	table := [256]u16{}
	for i in 0..256 {
		crc := u16(i) << 8
		for _ in 0..8 {
			crc = if crc & 0x8000 != 0 { (crc << 1) ^ u16(0x8005) } else { crc << 1 }
		}
		table[i] = crc
	}
	return table
}

fn crc8_update(crc u8, p &u8, n int) u8 {
	c := crc
	for i in 0..n {
		c = c_crc8_table[int(c ^ p[i])]
	}
	return c
}

fn crc16_update(crc u16, p &u8, n int) u16 {
	c := crc
	for i in 0..n {
		c = (c << 8) ^ c_crc16_table[int((c >> 8) ^ u16(p[i]))]
	}
	return c
}

// FLACFrameHeader is a parsed FLAC frame header.
struct FLACFrameHeader {
	block_size   int
	sample_rate  int // `0` if taken from STREAMINFO
	channels     int
	channel_mode int // `0` independent, `1` left/side, `2` right/side, `3` mid/side
	bits         int // `0` if taken from STREAMINFO
	is_variable  bool
	coded_number u64 // FLAC frame number, or sample number if `is_variable`
	header_len   int
}

c_block_sizes :: [16]int{
	// block sizes of the 4 bit codes or `0` for reserved or extra bytes
	0, 192, 576, 1152, 2304, 4608, 0, 0, 256, 512, 1024, 2048, 4096, 8192, 16384, 32768,
}
c_sample_rates :: [12]int{
	// sample rates of the 4 bit codes or `0` for STREAMINFO
	0, 88200, 176400, 192000, 8000, 16000, 22050, 24000, 32000, 44100, 48000, 96000,
}
c_sample_bits :: [8]int{
	// bits per sample of the 3 bit codes, or `0` for STREAMINFO and `-1` for reserved
	0, 8, 12, -1, 16, 20, 24, 32,
}

// parse_flac_frame_header parses FLAC frame header in `n` bytes at `p` into `h` and returns `false` if invalid.
fn parse_flac_frame_header(p &u8, n int, h &FLACFrameHeader) bool {
	if n < 6 || p[0] != 0xFF || p[1] & 0xFE != 0xF8 || p[3] & 1 != 0 {
		return false
	}
	h.is_variable = p[1] & 1 != 0
	size_code :: int(p[2] >> 4)
	rate_code :: int(p[2] & 0x0F)
	channel_code :: int(p[3] >> 4)
	bits_code :: int((p[3] >> 1) & 7)
	if size_code == 0 || rate_code == 15 || channel_code > 10 || c_sample_bits[bits_code] < 0 {
		return false
	}
	h.bits = c_sample_bits[bits_code]
	if channel_code < 8 {
		h.channels = channel_code + 1
		h.channel_mode = 0
	} else {
		h.channels = 2
		h.channel_mode = channel_code - 7
	}
	// UTF-8 like coded number of up to 7 bytes
	first :: p[4]
	extra := 0
	number := u64(0)
	if first & 0x80 == 0 {
		number = u64(first)
	} else if first == 0xFE {
		extra = 6
	} else {
		ones := 0
		for ones < 8 && (first << u8(ones)) & 0x80 != 0 {
			ones++
		}
		if ones < 2 || ones > 7 {
			return false
		}
		extra = ones - 1
		number = u64(first & (u8(0xFF) >> u8(ones + 1)))
	}
	pos := 5
	if pos + extra + 5 > n {
		return false
	}
	for _ in 0..extra {
		b :: p[pos]
		if b & 0xC0 != 0x80 {
			return false
		}
		number = (number << 6) | u64(b & 0x3F)
		pos++
	}
	h.coded_number = number
	if size_code == 6 {
		h.block_size = int(p[pos]) + 1
		pos++
	} else if size_code == 7 {
		h.block_size = (int(p[pos]) << 8 | int(p[pos + 1])) + 1
		pos += 2
	} else {
		h.block_size = c_block_sizes[size_code]
	}
	if rate_code < 12 {
		h.sample_rate = c_sample_rates[rate_code]
	} else if rate_code == 12 {
		h.sample_rate = int(p[pos]) * 1000
		pos++
	} else {
		h.sample_rate = int(p[pos]) << 8 | int(p[pos + 1])
		if rate_code == 14 {
			h.sample_rate *= 10
		}
		pos += 2
	}
	if crc8_update(u8(0), p, pos) != p[pos] {
		return false
	}
	h.header_len = pos + 1
	return true
}
