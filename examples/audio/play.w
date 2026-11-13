// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Plays a WAV, FLAC, MP3 or Ogg Vorbis file on default device
//
// Usage: wlang -b c run examples/audio/play.w <file> [pitch] [pan]
//
// TIP: You can use other W examples to generate sound:
//      `wlang -b c run examples/audio/small_tune.w save small_tune.mp3`
//   or `wlang -b c run examples/audio/record.w recording.mp3 10`

$import audio
$import strconv
$import time

struct Playback {
	is_done bool
}

// on_event runs on audio thread.
fn on_event(user_data &void, s &audio.Sound, event audio.SoundEvent) {
	if event == .ended {
		(&Playback(user_data)).is_done = true
	}
}

fn main() {
	args := arguments(context.@allocator)
	if args.len < 2 {
		println('usage: play <file> [pitch] [pan]')
		return
	}
	e := audio.new_engine() or {
		println(err.msg())
		return
	}
	defer {
		e.free()
	}
	playback := Playback{}
	s := e.new_sound_from_file(args[1], stream: true, callback: on_event, user_data: &playback) or {
		panic(err.msg())
	}
	if args.len > 2 {
		s.set_pitch(f32(strconv.atof64(args[2]) or { 1.0 }))
	}
	if args.len > 3 {
		s.set_pan(f32(strconv.atof64(args[3]) or { 0.0 }))
	}
	s.set_spatialization_enabled(false)
	println('playing ${args[1]} on ${e.get_device().context.backend_name()}, ${s.get_length_seconds():.1} s')
	s.start()
	for !playback.is_done && e.pump(100 * time.millisecond) {}
	s.free()
}
