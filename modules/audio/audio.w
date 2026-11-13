// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `audio` is a layer above the OS audio APIs heavily inspired by the API of the legendary miniaudio single
// header C lib.
//
// `audio` supports playback, capture, a node graph and a high level audio `Engine`.
//
// Use `-d audio_backend=<name>` to select a specific backend at compile time.
// Each OS has a default backend and `null` as a dummy/null device.
//
// The submodules `audio.wav`, `audio.flac`, `audio.mp3` and `audio.ogg` contains codecs that works
// with `Decoder` and `Encoder`.
//
// All audio is processed as interleaved `f32`.
// `Device` is used to convert between OS formats.
//
// ```w
// $import audio
//
// fn main() {
//   e := audio.new_engine() or { panic(err.msg()) }
//   defer { e.free() }
//   s := e.new_sound_from_file('music.flac', stream: true) or { panic(err.msg()) }
//   s.set_volume(0.5)
//   s.start()
// }
// ```
$import mem
$import math

pub c_max_channels :: $if @d.audio_max_channels {
	@d.audio_max_channels
} $else {
	32
}
pub c_max_node_bus_count :: $if @d.audio_max_node_bus_count {
	@d.audio_max_node_bus_count
} $else {
	8
}
pub c_block_pcm_frames :: $if @d.audio_block_pcm_frames {
	@d.audio_block_pcm_frames
} $else {
	512
}
pub c_max_listeners :: 4 // listeners per `Engine`

pub c_default_sample_rate :: 48000
pub c_default_channels :: 2
pub c_default_period_ms :: 10
pub c_default_periods :: 3

pub c_pi :: 3.14159265358979323846
pub c_tau :: 6.28318530717958647692

// Format represents the sample format of interleaved PCM data.
pub enum Format {
	unknown
	u8
	s16
	s24 // 3 packed bytes
	s32
	f32
}

// bytes returns the size in bytes of one sample of `f`, or `0` for `.unknown`.
pub fn (f Format) bytes() int {
	return match f {
		.unknown { 0 }
		.u8 { 1 }
		.s16 { 2 }
		.s24 { 3 }
		.s32 { 4 }
		.f32 { 4 }
	}
}

// name returns the name of `f`.
pub fn (f Format) name() string {
	return match f {
		.unknown { 'unknown' }
		.u8 { 'u8' }
		.s16 { 's16' }
		.s24 { 's24' }
		.s32 { 's32' }
		.f32 { 'f32' }
	}
}

// pcm_frame_bytes returns the size in bytes of one frame of `channels` samples of `format`.
pub fn pcm_frame_bytes(format Format, channels int) int {
	return format.bytes() * channels
}

pub struct DataFormat {
	format      Format = .f32
	channels    int
	sample_rate int
}

// db_to_linear returns the linear gain of `db` decibels.
pub fn db_to_linear(db f32) f32 {
	return math.powf(f32(10.0), db / f32(20.0))
}

// linear_to_db returns the decibels of linear gain `gain`.
pub fn linear_to_db(gain f32) f32 {
	return f32(20.0) * math.log10f(gain)
}

// clampf returns `x` clamped to `lo`..`hi`.
@[inline]
pub fn clampf(x f32, lo f32, hi f32) f32 {
	return if x < lo {
		lo
	} else if x > hi {
		hi
	} else {
		x
	}
}

// LCG is a small Linear Congruential Generator for noise and dither.
pub struct LCG {
	state i32 = 4321
}

// next_i32 returns the next random number of `l`.
@[inline]
pub fn (l &LCG) next_i32() i32 {
	l.state = i32(u32(48271) * u32(l.state) % u32(2147483647))
	return l.state
}

// next_f32 returns the next random number of `l` in -1.0..1.0.
@[inline]
pub fn (l &LCG) next_f32() f32 {
	return f32(f64(l.next_i32()) / f64(1073741823.5) - 1.0)
}

// seed seeds `l` with `seed`, or with `1` if `seed` is zero.
pub fn (l &LCG) seed(seed i32) {
	l.state = if seed == 0 { i32(1) } else { seed & 0x7FFFFFFF }
}

pub fn public_api(a mem.Allocator) []string {
	api := []string{@allocator: a}
	$for m in $typeof(Device).methods {
		$if m.is_pub {
			method := Device.$(m.name)
			api << 'Device.${m.name} ${$typeof(method).name}'@(a)
		}
	}
	$for m in $typeof(Engine).methods {
		$if m.is_pub {
			method := Engine.$(m.name)
			api << 'Engine.${m.name} ${$typeof(method).name}'@(a)
		}
	}
	$for m in $typeof(Sound).methods {
		$if m.is_pub {
			method := Sound.$(m.name)
			api << 'Sound.${m.name} ${$typeof(method).name}'@(a)
		}
	}
	$for m in $typeof(NodeGraph).methods {
		$if m.is_pub {
			method := NodeGraph.$(m.name)
			api << 'NodeGraph.${m.name} ${$typeof(method).name}'@(a)
		}
	}
	api.sort()
	return api
}

$load './convert.w'
$load './channels.w'
$load './ring_buffer.w'
$load './filters.w'
$load './generators.w'
$load './effects.w'
$load './resample.w'
$load './data_converter.w'
$load './data_source.w'
$load './audio_buffer.w'
$load './spatial.w'
$load './node_graph.w'
$load './nodes.w'
$load './decoder.w'
$load './encoder.w'
$load './device.w'
$load './resource_manager.w'
$load './engine.w'
$load './backends.w'
