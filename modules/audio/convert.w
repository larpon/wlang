// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import math

// DitherMode selects the dither to add if a sample converts to a smaller integer format.
pub enum DitherMode {
	none
	rectangle
	triangle
}

// sample_to_f32 returns the sample of `format` at `src` as a value in -1.0..1.0.
@[inline]
pub fn sample_to_f32(src &u8, format Format) f32 {
	return match format {
		.u8 {
			f32(int(src[0]) - 128) * f32(1.0 / 128.0)
		}
		.s16 {
			f32(*(&i16(src))) * f32(1.0 / 32768.0)
		}
		.s24 {
			f32(i32(u32(src[0]) << 8 | u32(src[1]) << 16 | u32(src[2]) << 24) >> 8) * f32(1.0 / 8388608.0)
		}
		.s32 {
			f32(f64(*(&i32(src))) * (1.0 / 2147483648.0))
		}
		.f32 {
			*(&f32(src))
		}
		.unknown {
			f32(0.0)
		}
	}
}

// f32_to_sample writes `v` clamped to the integer range as one sample of `format` at `dst`.
@[inline]
pub fn f32_to_sample(dst &u8, format Format, v f32) {
	match format {
		.u8 {
			dst[0] = u8(scale_clamped(v, 128.0) + 128)
		}
		.s16 {
			*(&i16(dst)) = i16(scale_clamped(v, 32768.0))
		}
		.s24 {
			s :: u32(i32(scale_clamped(v, 8388608.0)))
			dst[0] = u8(s & 0xFF)
			dst[1] = u8((s >> 8) & 0xFF)
			dst[2] = u8((s >> 16) & 0xFF)
		}
		.s32 {
			*(&i32(dst)) = i32(scale_clamped(v, 2147483648.0))
		}
		.f32 {
			*(&f32(dst)) = v
		}
		.unknown {}
	}
}

// scale_clamped returns `v` times `full_scale` rounded to the nearest int and clamped to `-full_scale..full_scale - 1`.
@[inline]
fn scale_clamped(v f32, full_scale f64) i64 {
	x :: f64(v) * full_scale
	s :: if x < 0.0 { i64(x - 0.5) } else { i64(x + 0.5) }
	max :: i64(full_scale) - 1
	return if s > max {
		max
	} else if s < -i64(full_scale) {
		-i64(full_scale)
	} else {
		s
	}
}

// dither_amount returns a random dither offset of one least significant bit of `format`, or `0`.
fn dither_amount(mode DitherMode, format Format, rng &LCG) f32 {
	lsb :: match format {
		.u8 { f32(1.0 / 128.0) }
		.s16 { f32(1.0 / 32768.0) }
		else { f32(0.0) }
	}
	if lsb == f32(0.0) {
		return f32(0.0)
	}
	return match mode {
		.none { f32(0.0) }
		.rectangle { rng.next_f32() * lsb * f32(0.5) }
		.triangle { (rng.next_f32() + rng.next_f32()) * lsb * f32(0.5) }
	}
}

// pcm_to_f32 converts `count` samples of `format` at `src` to `f32` at `dst`.
pub fn pcm_to_f32(dst &f32, src &void, format Format, count i64) {
	if format == .f32 {
		mem.memmove(dst, src, isize(count * 4))
		return
	}
	size :: isize(format.bytes())
	p := &u8(src)
	for i := i64(0); i < count; i++ {
		dst[i] = sample_to_f32(p, format)
		p = p + size
	}
}

// f32_to_pcm converts `count` `f32` samples at `src` to `format` at `dst` with `dither`. `rng` is the dither source.
pub fn f32_to_pcm(dst &void, format Format, src &f32, count i64, dither DitherMode, rng &LCG) {
	if format == .f32 {
		mem.memmove(dst, src, isize(count * 4))
		return
	}
	size :: isize(format.bytes())
	p := &u8(dst)
	for i := i64(0); i < count; i++ {
		v := src[i]
		if dither != .none {
			v += dither_amount(dither, format, rng)
		}
		f32_to_sample(p, format, v)
		p = p + size
	}
}

// convert_pcm converts `count` samples of `src_format` at `src` to `dst_format` at `dst`.
pub fn convert_pcm(dst &void, dst_format Format, src &void, src_format Format, count i64, dither DitherMode, rng &LCG) {
	if dst_format == src_format {
		mem.memmove(dst, src, isize(count * i64(src_format.bytes())))
		return
	}
	src_size :: isize(src_format.bytes())
	dst_size :: isize(dst_format.bytes())
	from := &u8(src)
	to := &u8(dst)
	for i := i64(0); i < count; i++ {
		v := sample_to_f32(from, src_format)
		if dither != .none && dst_format.bytes() < src_format.bytes() {
			v += dither_amount(dither, dst_format, rng)
		}
		f32_to_sample(to, dst_format, v)
		from = from + src_size
		to = to + dst_size
	}
}

// silence_pcm writes `count` samples of silence of `format` at `dst`.
pub fn silence_pcm(dst &void, format Format, count i64) {
	if format == .u8 {
		mem.memset(dst, 128, isize(count))
	} else {
		mem.memset(dst, 0, isize(count * i64(format.bytes())))
	}
}

// interleave_f32 interleaves `pcm_frames` frames of the `channels` planar buffers at `src` into `dst`.
pub fn interleave_f32(dst &f32, src &&f32, channels int, pcm_frames int) {
	for ch in 0..channels {
		plane :: src[ch]
		for f in 0..pcm_frames {
			dst[f * channels + ch] = plane[f]
		}
	}
}

// deinterleave_f32 splits `pcm_frames` interleaved frames of `channels` samples at `src` into the planar buffers at `dst`.
pub fn deinterleave_f32(dst &&f32, src &f32, channels int, pcm_frames int) {
	for ch in 0..channels {
		plane := dst[ch]
		for f in 0..pcm_frames {
			plane[f] = src[f * channels + ch]
		}
	}
}

// silence_f32 sets `count` samples at `dst` to zero.
@[inline]
pub fn silence_f32(dst &f32, count i64) {
	mem.memset(dst, 0, isize(count * 4))
}

// copy_f32 copies `count` samples from `src` to `dst`.
@[inline]
pub fn copy_f32(dst &f32, src &f32, count i64) {
	mem.memmove(dst, src, isize(count * 4))
}

// apply_volume_f32 applies `volume` to `count` samples at `dst` as a factor.
pub fn apply_volume_f32(dst &f32, count i64, volume f32) {
	if volume == f32(1.0) {
		return
	}
	for i := i64(0); i < count; i++ {
		dst[i] *= volume
	}
}

// mix_f32 mixes `count` samples of `src` times `volume` into `dst` by addition.
pub fn mix_f32(dst &f32, src &f32, count i64, volume f32) {
	if volume == f32(1.0) {
		for i := i64(0); i < count; i++ {
			dst[i] += src[i]
		}
		return
	}
	for i := i64(0); i < count; i++ {
		dst[i] += src[i] * volume
	}
}

// clip_f32 clamps `count` samples at `dst` to -1.0..1.0.
pub fn clip_f32(dst &f32, count i64) {
	for i := i64(0); i < count; i++ {
		dst[i] = clampf(dst[i], f32(-1.0), f32(1.0))
	}
}

// peak_f32 returns the largest absolute sample value of channel `ch` of `pcm_frames` frames of `channels` samples at `src`.
pub fn peak_f32(src &f32, pcm_frames int, channels int, ch int) f32 {
	peak := f32(0.0)
	for f in 0..pcm_frames {
		v := src[f * channels + ch]
		if v < f32(0.0) {
			v = -v
		}
		if v > peak {
			peak = v
		}
	}
	return peak
}

// rms_f32 returns the root mean square of channel `ch` of `pcm_frames` frames of `channels` samples at `src`.
pub fn rms_f32(src &f32, pcm_frames int, channels int, ch int) f32 {
	if pcm_frames == 0 {
		return f32(0.0)
	}
	sum := f64(0.0)
	for f in 0..pcm_frames {
		v :: f64(src[f * channels + ch])
		sum += v * v
	}
	return f32(math.sqrt(sum / f64(pcm_frames)))
}
