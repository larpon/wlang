// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// `tone` plays a generated waveform through the low level `audio.Device` API.
//
// The device calls the data callback `render` to produce sound by "rendering" periods of the wave.
//
// Example usage: wlang -b c run examples/audio/tone.w <sine|square|triangle|sawtooth|noise> [frequency]

$import audio
$import strconv
$import time

struct Synth {
	wave     audio.Waveform
	noise    audio.Noise
	is_noise bool
}

fn render(d &audio.Device, output &void, input &void, pcm_frames int) {
	synth := &Synth(d.user_data)
	if synth.is_noise {
		synth.noise.read(&f32(output), pcm_frames)
	} else {
		synth.wave.read(&f32(output), pcm_frames)
	}
}

fn main() {
	args := arguments(context.@allocator)
	if args.len < 2 {
		println('usage: tone <sine|square|triangle|sawtooth|noise> [frequency]')
		return
	}
	shape :: match args[1] {
		'square' { audio.WaveformType.square }
		'triangle' { .triangle }
		'sawtooth' { .sawtooth }
		else { .sine }
	}
	frequency :: if args.len > 2 { strconv.atof64(args[2]) or { 440.0 } } else { 440.0 }
	synth := Synth{
		wave:     audio.make_waveform(waveform_type: shape, channels: 2, sample_rate: 48000, frequency: frequency, amplitude: 0.2) or {
			panic(err.msg())
		}
		noise:    audio.make_noise(noise_type: .pink, channels: 2, amplitude: 0.2) or { panic(err.msg()) }
		is_noise: args[1] == 'noise'
	}
	d := audio.new_device(
		sample_rate:   48000
		playback:      audio.DeviceStreamConfig{
			format:   .f32
			channels: 2
		}
		data_callback: render
		user_data:     &synth
	) or {
		println(err.msg())
		return
	}
	println('${args[1]} on ${d.context.backend_name()}, latency ${d.latency_pcm_frames()} frames')
	d.start() or { panic(err.msg()) }
	// To enable support for backends and platform that has no threads available, we use `Device.pump` to either:
	// * sleep if a device thread exists
	// * manually "render" the wave periods in *this* main thread (used on VM and `jit` without threads)
	d.pump(2 * time.second)
	d.free()
}
