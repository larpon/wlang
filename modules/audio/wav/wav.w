// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// The `wav` module reads and writes RIFF/WAVE audio.
//
// ```w
// info := wav.parse(p, n, i64(n))!
// for f in 0..info.frames {
//   left := wav.sample_at(p, info, f, 0)
// }
// ```
$import encoding.binary

pub c_header_len :: 44 // header size of `.pcm` samples
pub c_float_header_len :: 58 // header size of `.float` samples
pub c_extensible_header_len :: 68 // header size of `.pcm` samples for > 2 channels
pub c_max_header_len :: c_extensible_header_len + 12

c_max_data :: i64(0xFFFFFFFF) // max RIFF chunk size
c_subformat_tail :: [14]u8{
	// KSDATAFORMAT_SUBTYPE GUID *excluding* 2 byte format tag
	0x00, 0x00, 0x00, 0x00, 0x10, 0x00, 0x80, 0x00, 0x00, 0xAA, 0x00, 0x38, 0x9B, 0x71,
}

pub enum Format {
	pcm // signed integers, unsigned for 8 bit
	float // IEEE 754 floats
}

pub struct Info {
	format      Format
	channels    int
	sample_rate int
	bits        int
	block_align int // bytes per frame
	data_off    i64
	data_len    i64
	pcm_frames  i64
}

union F32Bits {
	f f32
	u u32
}

union F64Bits {
	f f64
	u u64
}

// tag_eq returns `true` if the four bytes at `p` + `i` equals `tag`.
fn tag_eq(p &u8, i int, tag string) bool {
	return p[i] == tag.at(0) && p[i + 1] == tag.at(1) && p[i + 2] == tag.at(2) && p[i + 3] == tag.at(3)
}

// parse parses the header of a WAV file whose first `n` bytes are at `p` and whose full size is `total`.
pub fn parse(p &u8, n int, total i64) !Info {
	if n < 12 || !tag_eq(p, 0, 'RIFF') || !tag_eq(p, 8, 'WAVE') {
		return error('not a WAV file')
	}
	have_fmt := false
	format := Format.pcm
	channels := 0
	rate := 0
	bits := 0
	align := 0
	off := 12
	for off + 8 <= n {
		size :: i64(binary.read_le_u32_ptr(p, off + 4))
		if tag_eq(p, off, 'fmt ') {
			if size < 16 || i64(off) + 8 + 16 > i64(n) {
				return error('truncated fmt chunk')
			}
			tag := int(binary.read_le_u16_ptr(p, off + 8))
			channels = int(binary.read_le_u16_ptr(p, off + 10))
			rate = int(binary.read_le_u32_ptr(p, off + 12))
			align = int(binary.read_le_u16_ptr(p, off + 20))
			bits = int(binary.read_le_u16_ptr(p, off + 22))
			if tag == 0xFFFE {
				// WAVE_FORMAT_EXTENSIBLE
				if size < 40 || i64(off) + 8 + 40 > i64(n) {
					return error('truncated extensible fmt chunk')
				}
				tag = int(binary.read_le_u16_ptr(p, off + 32))
			}
			if tag == 1 {
				format = .pcm
			} else if tag == 3 {
				format = .float
			} else {
				return error('unsupported WAV encoding ${tag}, only PCM and float are read'@error)
			}
			have_fmt = true
		} else if tag_eq(p, off, 'data') {
			if !have_fmt {
				return error('data chunk before fmt chunk')
			}
			info :: check_fmt(format, channels, rate, bits, align)!
			data_off :: i64(off) + 8
			if data_off > total {
				return error('truncated data chunk')
			}
			data_len := size
			if data_len > total - data_off {
				data_len = total - data_off
			}
			pcm_frames :: data_len / i64(align)
			return Info{
				...info
				data_off:   data_off
				data_len:   pcm_frames * i64(align)
				pcm_frames: pcm_frames
			}
		}
		// pad chunks to even size
		next :: i64(off) + 8 + size + (size & 1)
		if next > i64(n) {
			break
		}
		off = int(next)
	}
	return error('no data chunk in the first ${n} bytes'@error)
}

fn check_fmt(format Format, channels int, rate int, bits int, align int) !Info {
	if channels < 1 {
		return error('${channels} channels'@error)
	}
	if rate < 1 {
		return error('unsupported sample rate ${rate}'@error)
	}
	if format == .pcm && bits != 8 && bits != 16 && bits != 24 && bits != 32 {
		return error('unsupported PCM sample size ${bits}'@error)
	}
	if format == .float && bits != 32 && bits != 64 {
		return error('unsupported float sample size ${bits}'@error)
	}
	if align != channels * bits / 8 {
		return error('block align ${align} does not match ${channels} x ${bits} bits'@error)
	}
	return Info{
		format:      format
		channels:    channels
		sample_rate: rate
		bits:        bits
		block_align: align
	}
}

// sample_at returns sample `ch` of frame `pcm_frame` as a value in -1.0..1.0.
// `p` is a pointer to the start of the file.
pub fn sample_at(p &u8, info Info, pcm_frame i64, ch int) f32 {
	q :: p + isize(info.data_off + pcm_frame * i64(info.block_align) + i64(ch * info.bits / 8))
	return decode_at(q, info.format, info.bits)
}

// decode_at returns the sample of `format` and `bits` at `q` as a value in -1.0..1.0.
pub fn decode_at(q &u8, format Format, bits int) f32 {
	if format == .float {
		if bits == 32 {
			return F32Bits{
				u: binary.read_le_u32_ptr(q, 0)
			}.f
		}
		return f32(F64Bits{
			u: binary.read_le_u64_ptr(q, 0)
		}.f)
	}
	return match bits {
		8 { f32(int(q[0]) - 128) / 128.0 }
		16 { f32(i16(binary.read_le_u16_ptr(q, 0))) / 32768.0 }
		24 { f32(i32(u32(q[0]) << 8 | u32(q[1]) << 16 | u32(q[2]) << 24) >> 8) / 8388608.0 }
		else { f32(f64(i32(binary.read_le_u32_ptr(q, 0))) / 2147483648.0) }
	}
}

// header_len returns the length, or size, of the header for `format` and `channels`.
pub fn header_len(format Format, channels int) int {
	if channels > 2 {
		return if format == .float { c_max_header_len } else { c_extensible_header_len }
	}
	return if format == .float { c_float_header_len } else { c_header_len }
}

// file_len returns the size of a file of `pcm_frames` frames.
pub fn file_len(format Format, channels int, bits int, pcm_frames i64) i64 {
	return i64(header_len(format, channels)) + pcm_frames * i64(channels * bits / 8)
}

// write_header writes the header of a file of `pcm_frames` frames to `dst`, at least `header_len(format, channels)` bytes long.
pub fn write_header(dst &u8, format Format, channels int, rate int, bits int, pcm_frames i64) ! {
	if channels > 65535 || i64(channels) * i64(bits) / 8 > 65535 {
		return error('${channels} channels of ${bits} bits do not fit a WAV frame'@error)
	}
	align :: channels * bits / 8
	check_fmt(format, channels, rate, bits, align)!
	header_size :: header_len(format, channels)
	if pcm_frames < 0 || pcm_frames > (c_max_data - i64(header_size) + 8) / i64(align) {
		return error('${pcm_frames} frames do not fit a WAV file'@error)
	}
	byte_rate :: i64(rate) * i64(align)
	if byte_rate > c_max_data {
		return error('byte rate ${byte_rate} does not fit a WAV file'@error)
	}
	data :: u32(pcm_frames * i64(align))
	extensible :: channels > 2
	tag :: if format == .float { u16(3) } else { u16(1) }
	write_tag(dst, 0, 'RIFF')
	binary.write_le_u32_ptr(dst, 4, u32(header_size - 8) + data)
	write_tag(dst, 8, 'WAVE')
	write_tag(dst, 12, 'fmt ')
	fmt_len :: if extensible { 40 } else if format == .float { 18 } else { 16 }
	binary.write_le_u32_ptr(dst, 16, u32(fmt_len))
	binary.write_le_u16_ptr(dst, 20, if extensible { u16(0xFFFE) } else { tag })
	binary.write_le_u16_ptr(dst, 22, u16(channels))
	binary.write_le_u32_ptr(dst, 24, u32(rate))
	binary.write_le_u32_ptr(dst, 28, u32(byte_rate))
	binary.write_le_u16_ptr(dst, 32, u16(align))
	binary.write_le_u16_ptr(dst, 34, u16(bits))
	off := 20 + fmt_len
	if extensible {
		// WAVE_FORMAT_EXTENSIBLE
		binary.write_le_u16_ptr(dst, 36, u16(22))
		binary.write_le_u16_ptr(dst, 38, u16(bits))
		binary.write_le_u32_ptr(dst, 40, u32(0))
		binary.write_le_u16_ptr(dst, 44, tag)
		for i, b in c_subformat_tail {
			dst[46 + i] = b
		}
	} else if format == .float {
		binary.write_le_u16_ptr(dst, 36, u16(0))
	}
	if format == .float {
		// non PCM fmt chunk should be followed by `fact` chunk
		write_tag(dst, off, 'fact')
		binary.write_le_u32_ptr(dst, off + 4, u32(4))
		binary.write_le_u32_ptr(dst, off + 8, u32(pcm_frames))
		off += 12
	}
	write_tag(dst, off, 'data')
	binary.write_le_u32_ptr(dst, off + 4, data)
}

// write_tag writes the four bytes of `tag` at `p` + `i`.
fn write_tag(p &u8, i int, tag string) {
	for k in 0..4 {
		p[i + k] = tag.at(k)
	}
}

// put_sample writes `v` as one sample of `format` and `bits` at `q`.
// `.pcm` samples are clamped to int range.
pub fn put_sample(q &u8, format Format, bits int, v f32) {
	if format == .float {
		if bits == 64 {
			binary.write_le_u64_ptr(q, 0, F64Bits{
				f: f64(v)
			}.u)
		} else {
			binary.write_le_u32_ptr(q, 0, F32Bits{
				f: v
			}.u)
		}
		return
	}
	match bits {
		8 {
			q[0] = u8(scale_sample(v, 128) + 128)
		}
		16 {
			binary.write_le_u16_ptr(q, 0, u16(i16(scale_sample(v, 32768))))
		}
		24 {
			s :: u32(i32(scale_sample(v, 8388608)))
			q[0] = u8(s & 0xFF)
			q[1] = u8((s >> 8) & 0xFF)
			q[2] = u8((s >> 16) & 0xFF)
		}
		32 {
			binary.write_le_u32_ptr(q, 0, u32(i32(scale_sample(v, 2147483648))))
		}
		else {
			panic('(${@code.file}:${@code.line}) unsupported PCM sample size ${bits}')
		}
	}
}

// scale_sample returns `v` times `full_scale` rounded + clamped to `-full_scale..full_scale - 1`.
fn scale_sample(v f32, full_scale i64) i64 {
	s :: round_half(f64(v) * f64(full_scale))
	if s >= full_scale {
		return full_scale - 1
	}
	return if s < -full_scale { -full_scale } else { s }
}

// round_half rounds `x` to the nearest int half away from zero.
fn round_half(x f64) i64 {
	return if x < 0.0 { i64(x - 0.5) } else { i64(x + 0.5) }
}

$load './stream.w'
