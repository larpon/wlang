// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A touch/pointer synthesizer.
//
// Hold a finger (or mouse button) on the window to play a tone and show colors.
//
// Left <-> right = pitch
// top <-> bottom = volume
//
// Run on desktop with:
//   wlang -b c run examples/audio/touch_synth.w
// Build an APK, or build, install and run it on an Android device:
//   wlang -os android -o touch_synth.apk examples/audio/touch_synth.w
//   wlang -os android run -device auto -log examples/audio/touch_synth.w
$import audio
$import gfx
$import math
$import os.input
$import time

c_sample_rate :: 48000 // PCM frames per second
c_low_frequency :: f32(110.0) // pitch at the left edge, A2
c_octaves :: f32(4.0) // octaves from the left to the right edge
c_glide :: f32(0.25) // part of the way to the target pitch and volume each period (for click removal)
c_window_width :: 480 // desktop window width, Android windows fill the screen
c_window_height :: 640 // desktop window height

struct Synth {
	wave             audio.Waveform
	frequency        f32
	amplitude        f32
	target_frequency f32
	target_amplitude f32
}

fn render(d &audio.Device, output &void, captured &void, pcm_frames int) {
	synth := &Synth(d.user_data)
	synth.frequency += (synth.target_frequency - synth.frequency) * c_glide
	synth.amplitude += (synth.target_amplitude - synth.amplitude) * c_glide
	synth.wave.set_frequency(f64(synth.frequency))
	synth.wave.set_amplitude(f64(synth.amplitude))
	synth.wave.read(&f32(output), pcm_frames)
}

fn (s &Synth) play(x f32, y f32, width f32, height f32) {
	along :: math.clamp(x / width, f32(0.0), f32(1.0))
	down :: math.clamp(y / height, f32(0.0), f32(1.0))
	s.target_frequency = c_low_frequency * f32(math.pow(2.0, f64(along * c_octaves)))
	s.target_amplitude = 0.05 + 0.3 * (1.0 - down)
}

fn (s &Synth) color() gfx.Color {
	pitch :: math.clamp(f32(math.log2(f64(s.target_frequency / c_low_frequency))) / c_octaves, f32(0.0), f32(1.0))
	level :: if s.target_amplitude > 0.0 { 0.4 + 0.6 * s.target_amplitude / 0.35 } else { 0.25 }
	return gfx.rgb(u8(255.0 * pitch * level), u8(80.0 * level), u8(255.0 * (1.0 - pitch) * level))
}

fn main() {
	synth := Synth{
		wave:             audio.make_waveform(waveform_type: .triangle, sample_rate: c_sample_rate, amplitude: 0.0) or {
			panic(err.msg())
		}
		frequency:        c_low_frequency
		target_frequency: c_low_frequency
	}
	device := audio.new_device(
		sample_rate:   c_sample_rate
		playback:      audio.DeviceStreamConfig{
			format:   .f32
			channels: 2
		}
		data_callback: render
		user_data:     &synth
	) or {
		// the colors still follow the finger without audio
		println('touch_synth: no audio: ${err.msg()}')
		nil
	}
	if device != nil {
		println('touch_synth: audio on ${device.context.backend_name()}')
		device.start() or { panic(err.msg()) }
	}

	ctx := gfx.new() or { panic(err.msg()) }
	window := ctx.make_window(width: c_window_width, height: c_window_height, title: 'W touch synth', sample_count: 1) or {
		println('touch_synth: no window: ${err.msg()}')
		ctx.free()
		if device != nil {
			device.free()
		}
		return
	}
	width := f32(c_window_width)
	height := f32(c_window_height)
	is_mouse_down := false
	finger := -1 // play touch / point
	event := input.Event{}
	run_time := time.new_stopwatch()
	for !ctx.window_should_close(window) {
		$if @d.auto_quit {
			if run_time.elapsed().seconds() >= f64(@d.auto_quit) {
				break
			}
		}
		for ctx.poll_event(&event) {
			match event.type {
				.resize {
					width = event.x
					height = event.y
				}
				.touch_down {
					if finger < 0 {
						finger = event.num
						synth.play(event.x, event.y, width, height)
					}
				}
				.touch_move {
					if event.num == finger {
						synth.play(event.x, event.y, width, height)
					}
				}
				.touch_up {
					if event.num == finger {
						finger = -1
						synth.target_amplitude = 0.0
					}
				}
				.mouse_down {
					is_mouse_down = true
					synth.play(event.x, event.y, width, height)
				}
				.mouse_move {
					if is_mouse_down {
						synth.play(event.x, event.y, width, height)
					}
				}
				.mouse_up {
					is_mouse_down = false
					synth.target_amplitude = 0.0
				}
				.focus_out {
					finger = -1
					is_mouse_down = false
					synth.target_amplitude = 0.0
					if device != nil {
						device.stop() or { println('touch_synth: ${err.msg()}') }
					}
				}
				.focus_in {
					if device != nil {
						device.start() or { println('touch_synth: ${err.msg()}') }
					}
				}
				else {}
			}
		}
		target := ctx.window_image(window) or { break }
		ctx.begin_pass(target: target, clear_color: synth.color()) or { panic(err.msg()) }
		ctx.end_pass()
		ctx.commit()
		ctx.present(window) or { println('touch_synth: ${err.msg()}') }
	}
	ctx.close_window(window)
	ctx.free()
	if device != nil {
		device.free()
	}
	println('touch_synth: done')
}
