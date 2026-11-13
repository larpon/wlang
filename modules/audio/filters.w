// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math

c_max_filter_order :: 8 // max order of `Filter` low and high pass cascades
c_max_filter_stages :: c_max_filter_order / 2 // max biquad sections of one `Filter`

// BiquadCoefficients for transfer function `(b0 + b1 z^-1 + b2 z^-2) / (a0 + a1 z^-1 + a2 z^-2)`
pub struct BiquadCoefficients {
	b0 f64 = 1.0
	b1 f64
	b2 f64
	a0 f64 = 1.0
	a1 f64
	a2 f64
}

pub struct Biquad {
	channels int
	b0       f32 = f32(1.0)
	b1       f32
	b2       f32
	a1       f32
	a2       f32
	r1       [c_max_channels]f32
	r2       [c_max_channels]f32
}

// make_biquad returns a biquad of `channels` channels with `coeffs`.
pub fn make_biquad(channels int, coeffs BiquadCoefficients) !Biquad {
	if channels < 1 || channels > c_max_channels {
		return error('audio: unsupported channel count ${channels}'@error)
	}
	bq := Biquad{
		channels: channels
	}
	bq.set_coefficients(coeffs)!
	return bq
}

// set_coefficients sets coefficients of `bq` and keeps its state for glitch free parameter changes.
pub fn (bq &Biquad) set_coefficients(coeffs BiquadCoefficients) ! {
	if coeffs.a0 == 0.0 {
		return error('audio: biquad `a0` is zero')
	}
	bq.b0 = f32(coeffs.b0 / coeffs.a0)
	bq.b1 = f32(coeffs.b1 / coeffs.a0)
	bq.b2 = f32(coeffs.b2 / coeffs.a0)
	bq.a1 = f32(coeffs.a1 / coeffs.a0)
	bq.a2 = f32(coeffs.a2 / coeffs.a0)
}

// reset resets `bq` and clears its state.
pub fn (bq &Biquad) reset() {
	bq.r1 = [c_max_channels]f32{}
	bq.r2 = [c_max_channels]f32{}
}

// process processes `pcm_frames` frames from `src` to `dst` with the filter. `src` and `dst` may be the same buffer.
pub fn (bq &Biquad) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: bq.channels
	for ch in 0..ch_count {
		// transposed direct form 2
		r1 := bq.r1[ch]
		r2 := bq.r2[ch]
		for f in 0..pcm_frames {
			i :: f * ch_count + ch
			x :: src[i]
			y :: bq.b0 * x + r1
			r1 = bq.b1 * x - bq.a1 * y + r2
			r2 = bq.b2 * x - bq.a2 * y
			dst[i] = y
		}
		bq.r1[ch] = r1
		bq.r2[ch] = r2
	}
}

// latency returns latency of `bq` in frames.
pub fn (bq &Biquad) latency() int {
	return 2
}

// response returns magnitude of the response of `bq` at `freq` Hz for `sample_rate`.
pub fn (bq &Biquad) response(freq f64, sample_rate int) f64 {
	w :: c_tau * freq / f64(sample_rate)
	cos1 :: math.cos(w)
	sin1 :: math.sin(w)
	cos2 :: math.cos(2.0 * w)
	sin2 :: math.sin(2.0 * w)
	num_re :: f64(bq.b0) + f64(bq.b1) * cos1 + f64(bq.b2) * cos2
	num_im :: -(f64(bq.b1) * sin1 + f64(bq.b2) * sin2)
	den_re :: 1.0 + f64(bq.a1) * cos1 + f64(bq.a2) * cos2
	den_im :: -(f64(bq.a1) * sin1 + f64(bq.a2) * sin2)
	return math.sqrt((num_re * num_re + num_im * num_im) / (den_re * den_re + den_im * den_im))
}

pub enum FilterType {
	lowpass
	highpass
	bandpass
	notch
	peaking // peaking EQ with boost or cut of `gain_db` around `cutoff`
	lowshelf
	highshelf
	allpass
}

// FilterConfig configures `make_filter`. The `order` of a `.lowpass` and `.highpass`.
// `.bandpass` has `order` 2, 4, 6 or 8 - all other types `order` = 2.
@[params]
pub struct FilterConfig {
	filter_type FilterType = .lowpass
	channels    int = 2
	sample_rate int = c_default_sample_rate
	cutoff      f64 = 1000.0 // cutoff, center or shelf frequency in Hz
	q           f64 = 0.7071067811865476
	gain_db     f64 // gain of `.peaking`, `.lowshelf` and `.highshelf`
	shelf_slope f64 = 1.0
	order       int = 2
}

// biquad_coefficients returns RBJ cookbook coefficients from `cfg` with quality `q`.
pub fn biquad_coefficients(cfg FilterConfig, q f64) BiquadCoefficients {
	filter_type :: cfg.filter_type
	sample_rate :: cfg.sample_rate
	cutoff :: cfg.cutoff
	gain_db :: cfg.gain_db
	shelf_slope :: cfg.shelf_slope
	w0 :: c_tau * clamp_cutoff(cutoff, sample_rate) / f64(sample_rate)
	cos_w0 :: math.cos(w0)
	sin_w0 :: math.sin(w0)
	alpha :: sin_w0 / (2.0 * q)
	a :: math.pow(10.0, gain_db / 40.0)
	return match filter_type {
		.lowpass {
			BiquadCoefficients{
				b0: (1.0 - cos_w0) / 2.0
				b1: 1.0 - cos_w0
				b2: (1.0 - cos_w0) / 2.0
				a0: 1.0 + alpha
				a1: -2.0 * cos_w0
				a2: 1.0 - alpha
			}
		}
		.highpass {
			BiquadCoefficients{
				b0: (1.0 + cos_w0) / 2.0
				b1: -(1.0 + cos_w0)
				b2: (1.0 + cos_w0) / 2.0
				a0: 1.0 + alpha
				a1: -2.0 * cos_w0
				a2: 1.0 - alpha
			}
		}
		.bandpass {
			BiquadCoefficients{
				b0: alpha
				b1: 0.0
				b2: -alpha
				a0: 1.0 + alpha
				a1: -2.0 * cos_w0
				a2: 1.0 - alpha
			}
		}
		.notch {
			BiquadCoefficients{
				b0: 1.0
				b1: -2.0 * cos_w0
				b2: 1.0
				a0: 1.0 + alpha
				a1: -2.0 * cos_w0
				a2: 1.0 - alpha
			}
		}
		.allpass {
			BiquadCoefficients{
				b0: 1.0 - alpha
				b1: -2.0 * cos_w0
				b2: 1.0 + alpha
				a0: 1.0 + alpha
				a1: -2.0 * cos_w0
				a2: 1.0 - alpha
			}
		}
		.peaking {
			BiquadCoefficients{
				b0: 1.0 + alpha * a
				b1: -2.0 * cos_w0
				b2: 1.0 - alpha * a
				a0: 1.0 + alpha / a
				a1: -2.0 * cos_w0
				a2: 1.0 - alpha / a
			}
		}
		.lowshelf {
			shelf_coefficients(false, a, cos_w0, sin_w0, shelf_slope)
		}
		.highshelf {
			shelf_coefficients(true, a, cos_w0, sin_w0, shelf_slope)
		}
	}
}

fn shelf_coefficients(is_high bool, a f64, cos_w0 f64, sin_w0 f64, shelf_slope f64) BiquadCoefficients {
	slope :: if shelf_slope <= 0.0 { 1.0 } else { shelf_slope }
	alpha :: sin_w0 / 2.0 * math.sqrt((a + 1.0 / a) * (1.0 / slope - 1.0) + 2.0)
	sqrt_a2 :: 2.0 * math.sqrt(a) * alpha
	if is_high {
		return BiquadCoefficients{
			b0: a * ((a + 1.0) + (a - 1.0) * cos_w0 + sqrt_a2)
			b1: -2.0 * a * ((a - 1.0) + (a + 1.0) * cos_w0)
			b2: a * ((a + 1.0) + (a - 1.0) * cos_w0 - sqrt_a2)
			a0: (a + 1.0) - (a - 1.0) * cos_w0 + sqrt_a2
			a1: 2.0 * ((a - 1.0) - (a + 1.0) * cos_w0)
			a2: (a + 1.0) - (a - 1.0) * cos_w0 - sqrt_a2
		}
	}
	return BiquadCoefficients{
		b0: a * ((a + 1.0) - (a - 1.0) * cos_w0 + sqrt_a2)
		b1: 2.0 * a * ((a - 1.0) - (a + 1.0) * cos_w0)
		b2: a * ((a + 1.0) - (a - 1.0) * cos_w0 - sqrt_a2)
		a0: (a + 1.0) + (a - 1.0) * cos_w0 + sqrt_a2
		a1: -2.0 * ((a - 1.0) + (a + 1.0) * cos_w0)
		a2: (a + 1.0) + (a - 1.0) * cos_w0 - sqrt_a2
	}
}

fn clamp_cutoff(cutoff f64, sample_rate int) f64 {
	nyquist :: f64(sample_rate) * 0.499
	return if cutoff > nyquist {
		nyquist
	} else if cutoff < 1.0 {
		1.0
	} else {
		cutoff
	}
}

pub struct OnePole {
	channels int
	is_high  bool
	a        f32
	y1       [c_max_channels]f32
	x1       [c_max_channels]f32
}

// set_cutoff sets cutoff of `p` to `cutoff` Hz at `sample_rate`.
pub fn (p &OnePole) set_cutoff(cutoff f64, sample_rate int) {
	p.a = f32(math.exp(-c_tau * clamp_cutoff(cutoff, sample_rate) / f64(sample_rate)))
}

// process processes `pcm_frames` frames from `src` to `dst` with the filter. `src` and `dst` may be the same buffer.
pub fn (p &OnePole) process(dst &f32, src &f32, pcm_frames int) {
	ch_count :: p.channels
	a :: p.a
	for ch in 0..ch_count {
		y1 := p.y1[ch]
		x1 := p.x1[ch]
		for f in 0..pcm_frames {
			i :: f * ch_count + ch
			x :: src[i]
			if p.is_high {
				y1 = (f32(1.0) + a) * f32(0.5) * (x - x1) + a * y1
				x1 = x
			} else {
				y1 = (f32(1.0) - a) * x + a * y1
			}
			dst[i] = y1
		}
		p.y1[ch] = y1
		p.x1[ch] = x1
	}
}

// response returns magnitude of the response of `p` at `freq` Hz for `sample_rate`.
pub fn (p &OnePole) response(freq f64, sample_rate int) f64 {
	w :: c_tau * freq / f64(sample_rate)
	a :: f64(p.a)
	// |1 - a e^-jw|^2
	den :: 1.0 - 2.0 * a * math.cos(w) + a * a
	if p.is_high {
		// (1 + a) / 2 (1 - e^-jw) / (1 - a e^-jw)
		return (1.0 + a) * 0.5 * math.sqrt((2.0 - 2.0 * math.cos(w)) / den)
	}
	return (1.0 - a) / math.sqrt(den)
}

// Filter is a low pass, high pass, band pass, notch, peaking EQ, shelf or all pass filter of interleaved `f32` frames.
pub struct Filter {
	config      FilterConfig
	stages      [c_max_filter_stages]Biquad
	stage_count int
	one_pole    OnePole
	has_pole    bool
}

// make_filter returns a filter of `cfg`.
pub fn make_filter(cfg FilterConfig) !Filter {
	if cfg.channels < 1 || cfg.channels > c_max_channels {
		return error('audio: unsupported channel count ${cfg.channels}'@error)
	}
	if cfg.sample_rate < 1 {
		return error('audio: unsupported sample rate ${cfg.sample_rate}'@error)
	}
	flt := Filter{}
	for i in 0..c_max_filter_stages {
		flt.stages[i].channels = cfg.channels
	}
	flt.one_pole.channels = cfg.channels
	flt.configure(cfg)!
	return flt
}

// configure configures the parameters of `f`.
// Filter state is kept for "glitch free" changes like EQ automation
// NOTE: `filter_type`, `order` and `channels` must stay the same *unless* `f` is `reset`
pub fn (f &Filter) configure(cfg FilterConfig) ! {
	order :: cfg.order
	if cfg.filter_type == .lowpass || cfg.filter_type == .highpass {
		if order < 1 || order > c_max_filter_order {
			return error('audio: unsupported filter order ${order}'@error)
		}
	} else if cfg.filter_type == .bandpass {
		if order < 2 || order > c_max_filter_order || order % 2 != 0 {
			return error('audio: unsupported band pass order ${order}'@error)
		}
	} else if order != 2 {
		return error('audio: unsupported order ${order} of ${cfg.filter_type}'@error)
	}
	if cfg.q <= 0.0 {
		return error('audio: filter `q` must be positive')
	}
	f.config = cfg
	f.stage_count = order / 2
	f.has_pole = order % 2 == 1
	if f.has_pole {
		f.one_pole.is_high = cfg.filter_type == .highpass
		f.one_pole.set_cutoff(cfg.cutoff, cfg.sample_rate)
	}
	for k in 0..f.stage_count {
		q := cfg.q
		if (cfg.filter_type == .lowpass || cfg.filter_type == .highpass) && order > 2 {
			// Butterworth pole angles of the cascade
			angle :: if order % 2 == 0 {
				c_pi * f64(2 * k + 1) / f64(2 * order)
			} else {
				c_pi * f64(k + 1) / f64(order)
			}
			q = 1.0 / (2.0 * math.cos(angle))
		}
		f.stages[k].set_coefficients(biquad_coefficients(cfg, q))!
	}
}

// reset resets `f` and clears its state.
pub fn (f &Filter) reset() {
	for k in 0..c_max_filter_stages {
		f.stages[k].reset()
	}
	f.one_pole.y1 = [c_max_channels]f32{}
	f.one_pole.x1 = [c_max_channels]f32{}
}

// process processes `pcm_frames` frames from `src` to `dst` with the filter. `src` and `dst` may be the same buffer.
pub fn (f &Filter) process(dst &f32, src &f32, pcm_frames int) {
	from := src
	if f.has_pole {
		f.one_pole.process(dst, from, pcm_frames)
		from = dst
	}
	for k in 0..f.stage_count {
		f.stages[k].process(dst, from, pcm_frames)
		from = dst
	}
	if from != dst {
		copy_f32(dst, src, i64(pcm_frames * f.config.channels))
	}
}

// latency returns latency of `f` in frames.
pub fn (f &Filter) latency() int {
	return f.stage_count * 2 + if f.has_pole { 1 } else { 0 }
}

// response_db returns gain in decibels of `f` at `freq` Hz to draw EQ curves.
pub fn (f &Filter) response_db(freq f64) f64 {
	mag := 1.0
	if f.has_pole {
		mag *= f.one_pole.response(freq, f.config.sample_rate)
	}
	for k in 0..f.stage_count {
		mag *= f.stages[k].response(freq, f.config.sample_rate)
	}
	return 20.0 * math.log10(if mag < 1e-12 { 1e-12 } else { mag })
}
