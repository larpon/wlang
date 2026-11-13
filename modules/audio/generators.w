// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math

c_pink_rows :: 16 // random rows of pink noise

pub enum WaveformType {
	sine
	square
	triangle
	sawtooth
	pulse // square with `duty_cycle`
}

@[params]
pub struct WaveformConfig {
	waveform_type WaveformType = .sine
	channels      int = 2
	sample_rate   int = c_default_sample_rate
	amplitude     f64 = 1.0
	frequency     f64 = 440.0
	duty_cycle    f64 = 0.5 // high part of a `.pulse` period in 0.0..1.0
}

pub struct Waveform {
	config  WaveformConfig
	advance f64 // phase change per frame where 0.0..1.0 is one period
	time    f64 // phase in 0.0..1.0
}

// make_waveform returns a configured waveform using `cfg`.
pub fn make_waveform(cfg WaveformConfig) !Waveform {
	if cfg.channels < 1 || cfg.channels > c_max_channels || cfg.sample_rate < 1 {
		return error('audio: unsupported waveform format ${cfg.channels} channels at ${cfg.sample_rate} Hz'@error)
	}
	return Waveform{
		config:  cfg
		advance: cfg.frequency / f64(cfg.sample_rate)
	}
}

// set_frequency sets frequency of `w` to `frequency` Hz.
pub fn (w &Waveform) set_frequency(frequency f64) {
	w.config.frequency = frequency
	w.advance = frequency / f64(w.config.sample_rate)
}

// set_amplitude sets amplitude of `w`.
pub fn (w &Waveform) set_amplitude(amplitude f64) {
	w.config.amplitude = amplitude
}

// set_type sets shape of `w`.
pub fn (w &Waveform) set_type(waveform_type WaveformType) {
	w.config.waveform_type = waveform_type
}

// set_sample_rate sets sample rate of `w`.
pub fn (w &Waveform) set_sample_rate(sample_rate int) {
	w.config.sample_rate = sample_rate
	w.advance = w.config.frequency / f64(sample_rate)
}

// seek seeks `w` to phase of frame `pcm_frame`.
pub fn (w &Waveform) seek(pcm_frame i64) {
	w.time = math.fmod(w.advance * f64(pcm_frame), 1.0)
}

// sample returns value of `w` at phase `t` in 0.0..1.0.
fn (w &Waveform) sample(t f64) f64 {
	amp :: w.config.amplitude
	return match w.config.waveform_type {
		.sine {
			math.sin(c_tau * t) * amp
		}
		.square {
			if t < 0.5 {
				amp
			} else {
				-amp
			}
		}
		.pulse {
			if t < w.config.duty_cycle {
				amp
			} else {
				-amp
			}
		}
		.triangle {
			// rises from -1 at t = 0 to 1 at t = 0.5
			(if t < 0.5 { 4.0 * t - 1.0 } else { 3.0 - 4.0 * t }) * amp
		}
		.sawtooth {
			(2.0 * t - 1.0) * amp
		}
	}
}

// read reads generated `pcm_frames` frames into `dst` and returns `pcm_frames`.
pub fn (w &Waveform) read(dst &f32, pcm_frames int) int {
	ch_count :: w.config.channels
	for f in 0..pcm_frames {
		v :: f32(w.sample(w.time))
		for ch in 0..ch_count {
			dst[f * ch_count + ch] = v
		}
		w.time += w.advance
		if w.time >= 1.0 {
			w.time -= math.floor(w.time)
		} else if w.time < 0.0 {
			w.time -= math.floor(w.time)
		}
	}
	return pcm_frames
}

pub enum NoiseType {
	white
	pink
	brownian
}

@[params]
pub struct NoiseConfig {
	noise_type         NoiseType = .white
	channels           int = 2
	amplitude          f64 = 1.0
	seed               i32 = 4321
	duplicate_channels bool // same value on all channels instead of independent noise
}

// Noise is for generating white, pink or brownian noise
pub struct Noise {
	config      NoiseConfig
	sample_rate int = c_default_sample_rate
	rng         LCG
	pink_rows   [c_max_channels][c_pink_rows]f64
	pink_sum    [c_max_channels]f64
	pink_index  [c_max_channels]u32
	brown_value [c_max_channels]f64
}

// make_noise returns a noise generator of `cfg`.
pub fn make_noise(cfg NoiseConfig) !Noise {
	if cfg.channels < 1 || cfg.channels > c_max_channels {
		return error('audio: unsupported noise channel count ${cfg.channels}'@error)
	}
	n := Noise{
		config: cfg
	}
	n.rng.seed(cfg.seed)
	return n
}

// set_amplitude sets amplitude of `n`.
pub fn (n &Noise) set_amplitude(amplitude f64) {
	n.config.amplitude = amplitude
}

// set_type sets "color" of `n`.
pub fn (n &Noise) set_type(noise_type NoiseType) {
	n.config.noise_type = noise_type
}

fn (n &Noise) next_sample(ch int) f64 {
	white :: f64(n.rng.next_f32())
	return match n.config.noise_type {
		.white {
			white * n.config.amplitude
		}
		.pink {
			// Voss-McCartney
			n.pink_index[ch]++
			index :: n.pink_index[ch]
			if index != 0 {
				row := 0
				for (index >> u32(row)) & 1 == 0 && row < c_pink_rows - 1 {
					row++
				}
				n.pink_sum[ch] -= n.pink_rows[ch][row]
				n.pink_rows[ch][row] = f64(n.rng.next_f32())
				n.pink_sum[ch] += n.pink_rows[ch][row]
			}
			clamp_unit((n.pink_sum[ch] + white) / f64(c_pink_rows + 1) * 2.0) * n.config.amplitude
		}
		.brownian {
			v := n.brown_value[ch] + white * 0.0625
			if v > 1.0 || v < -1.0 {
				v = n.brown_value[ch] - white * 0.0625
			}
			n.brown_value[ch] = v
			v * n.config.amplitude
		}
	}
}

// read reads `pcm_frames` generated frames into `dst` and returns `pcm_frames`.
pub fn (n &Noise) read(dst &f32, pcm_frames int) int {
	ch_count :: n.config.channels
	for f in 0..pcm_frames {
		if n.config.duplicate_channels {
			v :: f32(n.next_sample(0))
			for ch in 0..ch_count {
				dst[f * ch_count + ch] = v
			}
		} else {
			for ch in 0..ch_count {
				dst[f * ch_count + ch] = f32(n.next_sample(ch))
			}
		}
	}
	return pcm_frames
}

fn clamp_unit(x f64) f64 {
	return if x > 1.0 {
		1.0
	} else if x < -1.0 {
		-1.0
	} else {
		x
	}
}
