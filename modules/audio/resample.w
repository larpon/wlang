// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import math

c_sinc_resolution :: 256

pub enum ResampleAlgorithm {
	linear // cheap linear interpolation and low pass filter
	sinc // high quality Kaiser windowed sinc
}

@[params]
pub struct ResamplerConfig {
	channels        int = 2
	sample_rate_in  int = c_default_sample_rate
	sample_rate_out int = c_default_sample_rate
	algorithm       ResampleAlgorithm = .linear
	lpf_order       int = 4 // low pass order of `.linear` (`0` disables)
	sinc_half_width int = 16 // input frames on each side of `.sinc`
	allocator       mem.Allocator
}

pub struct ProcessResult {
	pcm_frames_in  int
	pcm_frames_out int
}

// Resampler converts sample rate of interleaved `f32` frames.
pub struct Resampler {
	config     ResamplerConfig
	ratio      f64 // input frames per output frame
	t          f64 // position past `history` frame `taps / 2 - 1` that loads a frame at `>= 1`
	taps       int // `history` frame count of 2 for `.linear` and more for `.sinc`
	history    []f32 // last `taps` input frames, oldest first
	sinc_table []f32 // sinc on 0..`sinc_half_width` frames
	window     []f32 // Kaiser window on 0..`sinc_half_width` frames
	cutoff     f64 // relative cutoff of `.sinc` (1.0 is input Nyquist frequency)
	lpf        Filter
	has_lpf    bool
}

// new_resampler returns a heap allocated `Resampler`.
pub fn new_resampler(cfg ResamplerConfig) !&Resampler {
	if cfg.channels < 1 || cfg.channels > c_max_channels {
		return error('audio: unsupported resampler channel count ${cfg.channels}'@error)
	}
	if cfg.sample_rate_in < 1 || cfg.sample_rate_out < 1 {
		return error('audio: unsupported resample rates ${cfg.sample_rate_in} -> ${cfg.sample_rate_out}'@error)
	}
	if cfg.algorithm == .sinc && (cfg.sinc_half_width < 2 || cfg.sinc_half_width > 64) {
		return error('audio: unsupported sinc half width ${cfg.sinc_half_width}'@error)
	}
	alloc :: __pick_allocator(cfg.allocator, context.@allocator)
	taps :: if cfg.algorithm == .sinc { cfg.sinc_half_width * 2 } else { 2 }
	r := &Resampler{
		config:     ResamplerConfig{
			...cfg
			allocator: alloc
		}
		taps:       taps
		t:          f64(taps / 2 + 1)
		history:    []f32{len: taps * cfg.channels, @allocator: alloc}
		@allocator: alloc
	}
	if cfg.algorithm == .sinc {
		half :: cfg.sinc_half_width
		size :: half * c_sinc_resolution + 2
		r.sinc_table = []f32{len: size, @allocator: alloc}
		r.window = []f32{len: size, @allocator: alloc}
		beta :: 8.6
		i0_beta :: bessel_i0(beta)
		for j in 0..size {
			x :: f64(j) / f64(c_sinc_resolution)
			r.sinc_table[j] = f32(if j == 0 { 1.0 } else { math.sin(c_pi * x) / (c_pi * x) })
			ratio :: x / f64(half)
			r.window[j] = if ratio >= 1.0 {
				f32(0.0)
			} else {
				f32(bessel_i0(beta * math.sqrt(1.0 - ratio * ratio)) / i0_beta)
			}
		}
	}
	r.set_ratio(f64(cfg.sample_rate_in) / f64(cfg.sample_rate_out))!
	return r
}

fn bessel_i0(x f64) f64 {
	sum := 1.0
	term := 1.0
	for k in 1..64 {
		term *= (x / (2.0 * f64(k))) * (x / (2.0 * f64(k)))
		sum += term
		if term < sum * 1e-12 {
			break
		}
	}
	return sum
}

// free frees `r`.
pub fn (r &Resampler) free() {
	alloc :: r.config.allocator
	r.history.free()
	if r.config.algorithm == .sinc {
		r.sinc_table.free()
		r.window.free()
	}
	alloc.free(r)
}

// set_rate sets input and output sample rates.
pub fn (r &Resampler) set_rate(sample_rate_in int, sample_rate_out int) ! {
	if sample_rate_in < 1 || sample_rate_out < 1 {
		return error('audio: unsupported resample rates ${sample_rate_in} -> ${sample_rate_out}'@error)
	}
	r.config.sample_rate_in = sample_rate_in
	r.config.sample_rate_out = sample_rate_out
	r.set_ratio(f64(sample_rate_in) / f64(sample_rate_out))!
}

// set_ratio sets input frames per output frame.
// NOTE: `ratio` of `2.0` is one octave up
pub fn (r &Resampler) set_ratio(ratio f64) ! {
	if ratio <= 0.0 || ratio > 256.0 {
		return error('audio: unsupported resample ratio ${ratio}'@error)
	}
	r.ratio = ratio
	r.cutoff = if ratio > 1.0 { 1.0 / ratio } else { 1.0 }
	if r.config.algorithm == .linear && r.config.lpf_order > 0 && ratio != 1.0 {
		out_rate :: r.config.sample_rate_out
		cutoff :: f64(out_rate) * 0.5 * (if ratio > 1.0 { 1.0 / ratio } else { 1.0 }) * 0.95
		cfg :: FilterConfig{
			filter_type: .lowpass
			channels:    r.config.channels
			sample_rate: out_rate
			cutoff:      if ratio < 1.0 { f64(out_rate) * 0.5 * ratio * 0.95 } else { cutoff }
			order:       r.config.lpf_order
		}
		if r.has_lpf {
			r.lpf.configure(cfg)!
		} else {
			r.lpf = make_filter(cfg)!
			r.has_lpf = true
		}
	} else {
		r.has_lpf = false
	}
}

// reset resets `r`.
pub fn (r &Resampler) reset() {
	silence_f32(r.history.data, i64(r.history.len))
	// lookahead before first output so frame 0 is output at time 0
	r.t = f64(r.taps / 2 + 1)
	if r.has_lpf {
		r.lpf.reset()
	}
}

// process processes up to `src_pcm_frames` frames at `src` into up to `dst_pcm_frames` frames at `dst`.
pub fn (r &Resampler) process(src &f32, src_pcm_frames int, dst &f32, dst_pcm_frames int) ProcessResult {
	ch_count :: r.config.channels
	taps :: r.taps
	consumed := 0
	produced := 0
	for produced < dst_pcm_frames {
		for r.t >= 1.0 && consumed < src_pcm_frames {
			// shift in next input frame
			mem.memmove(&r.history[0], &r.history[ch_count], isize((taps - 1) * ch_count * 4))
			copy_f32(&r.history[(taps - 1) * ch_count], &src[consumed * ch_count], i64(ch_count))
			consumed++
			r.t -= 1.0
		}
		if r.t >= 1.0 {
			break
		}
		out := &dst[produced * ch_count]
		if r.config.algorithm == .linear {
			t :: f32(r.t)
			for ch in 0..ch_count {
				x0 :: r.history[ch]
				x1 :: r.history[ch_count + ch]
				out[ch] = x0 + (x1 - x0) * t
			}
		} else {
			r.sinc_pcm_frame(out)
		}
		produced++
		r.t += r.ratio
	}
	if r.has_lpf && produced > 0 {
		r.lpf.process(dst, dst, produced)
	}
	return ProcessResult{
		pcm_frames_in:  consumed
		pcm_frames_out: produced
	}
}

// sinc_pcm_frame writes windowed sinc interpolated frame at `t` to `out`.
fn (r &Resampler) sinc_pcm_frame(out &f32) {
	ch_count :: r.config.channels
	half :: r.config.sinc_half_width
	cutoff :: r.cutoff
	for ch in 0..ch_count {
		out[ch] = f32(0.0)
	}
	for k in 0..r.taps {
		// distance from the output position `half - 1 + t` to tap `k`
		d := f64(half - 1) + r.t - f64(k)
		if d < 0.0 {
			d = -d
		}
		if d >= f64(half) {
			continue
		}
		weight :: f32(cutoff) * table_at(r.sinc_table, d * cutoff) * table_at(r.window, d)
		for ch in 0..ch_count {
			out[ch] += r.history[k * ch_count + ch] * weight
		}
	}
}

// table_at returns linear interpolation of `table` at `x` frames.
@[inline]
fn table_at(table []f32, x f64) f32 {
	pos :: x * f64(c_sinc_resolution)
	j :: int(pos)
	if j >= table.len - 1 {
		return table[table.len - 1]
	}
	frac :: f32(pos - f64(j))
	return table[j] + (table[j + 1] - table[j]) * frac
}

// required_input_pcm_frames returns input frames needed to produce `pcm_frames_out` frames.
pub fn (r &Resampler) required_input_pcm_frames(pcm_frames_out int) int {
	if pcm_frames_out <= 0 {
		return 0
	}
	return int(math.floor(r.t + f64(pcm_frames_out - 1) * r.ratio))
}

// expected_output_pcm_frames returns frames produced from `pcm_frames_in` input frames.
pub fn (r &Resampler) expected_output_pcm_frames(pcm_frames_in int) int {
	n :: math.ceil((f64(pcm_frames_in) + 1.0 - r.t) / r.ratio)
	return if n < 0.0 { 0 } else { int(n) }
}

// input_latency returns input frames that `r` reads ahead.
pub fn (r &Resampler) input_latency() int {
	return r.taps / 2
}

// output_latency returns latency of `r` in output frames.
// NOTE: always `0` because lookahead is loaded first
pub fn (r &Resampler) output_latency() int {
	return 0
}
