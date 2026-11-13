// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Example of a small programmatic DAW using the `audio` module.
//
// The example implements tracks of clips on a timeline and a transport with locate and loop region.
// ... as well as clips, fades, channels, bus volume and pan, EQ, compressor and a reverb send.
// ... other parts are volume automation, solo and mute, punch recording (of a live input) to new clip,
// master with EQ, limiter, metera and bounce to FLAC...
//
// The example can render without a real audio device for a better headless experience. Enjoy :)

$import audio
$import os
$import time

$load './daw/session.w'

fn play_file(path string) {
	player := audio.new_engine() or {
		println(err.msg())
		return
	}
	sound := player.new_sound_from_file(path, decode: true, no_spatialization: true) or { panic(err.msg()) }
	println('playing bounce on ${player.get_device().context.backend_name()}')
	sound.start()
	for !sound.has_ended() && player.pump(50 * time.millisecond) {}
	sound.free()
	player.free()
}

fn main() {
	is_play :: 'play' in arguments(context.temp_allocator)
	bars :: if is_play { c_chords.len } else { 1 }
	session := new_session(if is_play { 32000 } else { 8000 }, false) or { panic(err.msg()) }
	beat :: session.beat
	bar :: beat * c_beats_per_bar
	length :: if is_play { bar * i64(bars) } else { bar / 2 }
	song := new_song(session, bars, length)
	recorder := song.recorder
	punch_in :: length / 4
	punch_out :: length * 3 / 4

	block := []f32{len: int(length) * 2}
	session.locate(0)
	session.render(block, int(punch_in))
	recorder.is_enabled = true
	session.render(block, int(punch_out - punch_in))
	recorder.is_enabled = false
	session.render(block, int(length - punch_out))
	take := song.add_take(session, punch_in)
	println('recorded ${take.length} frames on `${song.lead.name}` from frame ${punch_in}')
	// loop second half twice with drums in solo mode
	song.drums.is_soloed = true
	session.loop_begin = length / 2
	session.loop_end = length
	session.is_looping = true
	session.locate(session.loop_begin)
	session.render(block, int(length))
	println('looped to frame ${session.position}, ${session.engine.get_time()} frames played in total')
	// bounce complete session / tracks
	song.drums.is_soloed = false
	session.is_looping = false
	session.peak = f32(0.0)
	path := os.join_path(os.w_tmp_dir(), 'w_audio_daw_${os.getpid()}.flac')
	enc := audio.new_encoder_to_file(path, encoding: .flac, channels: 2, sample_rate: session.rate) or { panic(err.msg()) }
	session.locate(0)
	for done := i64(0); done < length; done += beat {
		session.render(block, int(beat))
		enc.write_f32(block.data, int(beat)) or { panic(err.msg()) }
	}
	enc.finish() or { panic(err.msg()) }
	enc.free()
	bounce := audio.decode_file(path) or { panic(err.msg()) }
	println('bounced ${bounce.pcm_frames} frames of ${session.tracks.len} tracks, master peak ${audio.linear_to_db(session.peak):.0} dBFS')
	println('limiter ceiling: ${session.peak <= f32(0.95)}')
	if is_play {
		play_file(path)
	} else {
		println('run with `play` to listen')
	}
	bounce.free()
	os.rm(path) or {}
	session.free()
	song.free()
	block.free()
}
