// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Session, tracks, clips and song for the DAW examples

$import audio
$import math

c_block :: 256
c_bpm :: 120
c_beats_per_bar :: 4
c_tau :: 6.28318530717958647692

// MIDI notes
c_chords :: [8][3]int{
	[3]int{60, 64, 67}, [3]int{59, 62, 67}, [3]int{60, 64, 69}, [3]int{60, 65, 69},
	[3]int{60, 64, 67}, [3]int{59, 62, 67}, [3]int{60, 64, 69}, [3]int{60, 65, 69},
}
c_bass :: [8]int{36, 43, 45, 41, 36, 43, 45, 41}
c_melody :: [8][8]int{
	[8]int{72, 0, 76, 0, 79, 77, 76, 74},
	[8]int{74, 0, 71, 0, 74, 76, 74, 71},
	[8]int{72, 0, 76, 0, 81, 79, 76, 72},
	[8]int{77, 76, 74, 72, 74, 0, 0, 0},
	[8]int{79, 0, 76, 0, 72, 74, 76, 79},
	[8]int{83, 81, 79, 0, 74, 0, 79, 0},
	[8]int{81, 0, 79, 76, 72, 0, 76, 79},
	[8]int{77, 76, 74, 72, 72, 0, 0, 0},
}

enum Osc {
	sine
	triangle
	saw
	square
}

struct Clip {
	buffer   &audio.AudioBuffer
	source   audio.DataSource
	sound    &audio.Sound
	start    i64 // timeline frame
	offset   i64
	length   i64
	fade_in  i64 // PCM frames
	fade_out i64 // PCM frames
}

struct AutomationPoint {
	time  i64
	value f32
}

struct Track {
	name       string
	bus        &audio.Sound
	eq         &audio.FilterNode
	comp       &audio.CompressorNode
	send       &audio.SplitterNode
	clips      []&Clip
	automation []AutomationPoint
	volume     f32 = 1.0 // fader volume on top of the automation
	is_muted   bool
	is_soloed  bool
}

struct Session {
	engine     &audio.Engine
	rate       int
	beat       i64 // frames per beat
	tracks     []&Track
	master     &audio.Sound
	eq         &audio.FilterNode
	limiter    &audio.CompressorNode
	reverb     &audio.ReverbNode
	position   i64 // transport position on the timeline
	locate_pos i64 // `position` at the last `locate`
	locate_at  i64 // engine time at the last `locate`
	loop_begin i64
	loop_end   i64
	is_looping bool
	peak       f32
}

// new_session returns a session at `rate` Hz that plays on the default device if `use_device` is `true`.
fn new_session(rate int, use_device bool) !&Session {
	engine := audio.new_engine(no_device: !use_device, channels: 2, sample_rate: rate)!
	graph := engine.get_graph()
	session := &Session{
		engine:  engine
		rate:    rate
		beat:    i64(rate * 60 / c_bpm)
		tracks:  []&Track{}
		master:  engine.new_sound_group(no_attachment: true) or { panic(err.msg()) }
		eq:      graph.new_filter_node(filter_type: .highshelf, cutoff: 2500.0, gain_db: -3.0) or { panic(err.msg()) }
		limiter: graph.new_compressor_node(threshold_db: -1.0, ratio: 1000.0, attack_ms: 0.1, release_ms: 50.0) or {
			panic(err.msg())
		}
		reverb:  graph.new_reverb_node(room_size: 0.7, wet: 0.6, dry: 0.0) or { panic(err.msg()) }
	}
	session.master.set_volume(f32(0.6))
	session.master.get_node().attach(session.eq.node) or { panic(err.msg()) }
	session.eq.node.attach(session.limiter.node) or { panic(err.msg()) }
	session.limiter.node.attach(graph.get_endpoint()) or { panic(err.msg()) }
	session.reverb.node.attach(session.master.get_node()) or { panic(err.msg()) }
	return session
}

// add_track returns a new track with a channel strip.
// The strip has a bus, EQ, a compressor and a send to the reverb at `send_level`.
fn (session &Session) add_track(name string, send_level f32) &Track {
	engine := session.engine
	graph := engine.get_graph()
	track := &Track{
		name:       name
		bus:        engine.new_sound_group(no_attachment: true) or { panic(err.msg()) }
		eq:         graph.new_filter_node(filter_type: .peaking, cutoff: 3000.0, gain_db: 2.0) or { panic(err.msg()) }
		comp:       graph.new_compressor_node(threshold_db: -18.0, ratio: 3.0) or { panic(err.msg()) }
		send:       graph.new_splitter_node(0, 2) or { panic(err.msg()) }
		clips:      []&Clip{}
		automation: []AutomationPoint{}
	}
	track.bus.get_node().attach(track.eq.node) or { panic(err.msg()) }
	track.eq.node.attach(track.comp.node) or { panic(err.msg()) }
	track.comp.node.attach(track.send.node) or { panic(err.msg()) }
	track.send.node.attach_output_bus(0, session.master.get_node(), 0) or { panic(err.msg()) }
	track.send.node.attach_output_bus(1, session.reverb.node, 0) or { panic(err.msg()) }
	track.send.node.set_output_bus_volume(1, send_level)
	session.tracks << track
	return track
}

// add_clip adds a clip of `length` frames of `buffer` from `offset` to track `track` at timeline frame `start`.
fn (session &Session) add_clip(track &Track, buffer &audio.AudioBuffer, start i64, offset i64, length i64) &Clip {
	view := audio.new_audio_buffer(channels: buffer.channels, sample_rate: buffer.sample_rate, data: buffer.data) or {
		panic(err.msg())
	}
	clip := &Clip{
		buffer: view
		source: view.data_source()
		sound:  nil
		start:  start
		offset: offset
		length: length
	}
	clip.source.set_range(offset, offset + length) or { panic(err.msg()) }
	clip.sound = session.engine.new_sound_from_data_source(&clip.source, group: track.bus, no_spatialization: true) or {
		panic(err.msg())
	}
	track.clips << clip
	return clip
}

// locate locates the transport at `position` and schedules all clips sample exactly from there.
fn (session &Session) locate(position i64) {
	now :: session.engine.get_time()
	session.position = position
	session.locate_pos = position
	session.locate_at = now
	for track in session.tracks {
		for clip in track.clips {
			clip.sound.stop()
			if clip.start + clip.length <= position {
				continue
			}
			into :: if position > clip.start { position - clip.start } else { i64(0) }
			clip.sound.seek(clip.offset + into) or { panic(err.msg()) }
			start_at :: now + (if clip.start > position { clip.start - position } else { i64(0) })
			clip.sound.set_start_time(start_at)
			clip.sound.set_stop_time_with_fade(start_at + clip.length - into, clip.fade_out)
			if into < clip.fade_in {
				clip.sound.set_fade(f32(into) / f32(clip.fade_in), f32(1.0), clip.fade_in - into)
			} else {
				clip.sound.set_fade(f32(1.0), f32(1.0), 0)
			}
			clip.sound.start()
		}
	}
}

fn (track &Track) automation_value(pcm_frame i64) f32 {
	if track.automation.len == 0 {
		return f32(1.0)
	}
	if pcm_frame <= track.automation[0].time {
		return track.automation[0].value
	}
	for index in 1..track.automation.len {
		next :: track.automation[index]
		if pcm_frame < next.time {
			prev :: track.automation[index - 1]
			return prev.value + (next.value - prev.value) * f32(pcm_frame - prev.time) / f32(next.time - prev.time)
		}
	}
	return track.automation[track.automation.len - 1].value
}

// apply_mix applies the automation, mute and solo to the bus volumes.
fn (session &Session) apply_mix() {
	any_solo := false
	for track in session.tracks {
		any_solo = any_solo || track.is_soloed
	}
	for track in session.tracks {
		silent :: track.is_muted || (any_solo && !track.is_soloed)
		track.bus.set_volume(if silent { f32(0.0) } else { track.automation_value(session.position) * track.volume })
	}
}

// render renders `pcm_frames` frames of the session into `dst`. It wraps at the loop end.
fn (session &Session) render(dst []f32, pcm_frames int) {
	done := 0
	for done < pcm_frames {
		count := if pcm_frames - done < c_block { pcm_frames - done } else { c_block }
		if session.is_looping && session.position + i64(count) > session.loop_end {
			count = int(session.loop_end - session.position)
		}
		session.apply_mix()
		session.engine.read(&dst[done * 2], count)
		for ch in 0..2 {
			channel_peak :: audio.peak_f32(&dst[done * 2], count, 2, ch)
			if channel_peak > session.peak {
				session.peak = channel_peak
			}
		}
		session.position += i64(count)
		done += count
		if session.is_looping && session.position >= session.loop_end {
			session.locate(session.loop_begin)
		}
	}
}

fn note_freq(note int) f64 {
	return 440.0 * math.pow(2.0, f64(note - 69) / 12.0)
}

// osc returns the value of oscillator `kind` at `phase` in 0.0..1.0.
fn osc(kind Osc, phase f64) f64 {
	return match kind {
		.sine { math.sin(phase * c_tau) }
		.triangle { 1.0 - 4.0 * math.abs(phase - 0.5) }
		.saw { 2.0 * phase - 1.0 }
		.square {
			if phase < 0.5 {
				0.6
			} else {
				-0.6
			}
		}
	}
}

fn new_buffer(rate int, pcm_frames i64) &audio.AudioBuffer {
	return audio.new_audio_buffer(channels: 1, sample_rate: rate, pcm_frames: pcm_frames) or { panic(err.msg()) }
}

// add_tone adds a tone of `freq` Hz to `buffer` at frame `at` for `pcm_frames` frames.
// The tone has a 5 ms attack and falls by `decay` per second.
fn add_tone(buffer &audio.AudioBuffer, kind Osc, freq f64, at i64, pcm_frames i64, amp f64, decay f64) {
	rate :: f64(buffer.sample_rate)
	attack :: rate * 0.005
	fall :: math.pow(decay, 1.0 / rate)
	gain := amp
	phase := 0.0
	for frame in 0..pcm_frames {
		if at + frame >= buffer.pcm_frames {
			break
		}
		env :: if f64(frame) < attack { f64(frame) / attack } else { 1.0 }
		buffer.data[at + frame] += f32(osc(kind, phase) * gain * env)
		phase += freq / rate
		phase -= math.floor(phase)
		gain *= fall
	}
}

// add_kick adds a kick drum to `buffer` at frame `at` with a pitch falling from 150 Hz to 45 Hz.
fn add_kick(buffer &audio.AudioBuffer, at i64) {
	rate :: f64(buffer.sample_rate)
	phase := 0.0
	for frame in 0..i64(rate * 0.3) {
		if at + frame >= buffer.pcm_frames {
			break
		}
		elapsed :: f64(frame) / rate
		freq :: 45.0 + 105.0 * math.exp(-elapsed * 30.0)
		buffer.data[at + frame] += f32(math.sin(phase * c_tau) * 0.9 * math.exp(-elapsed * 9.0))
		phase += freq / rate
	}
}

// add_noise adds noise to `buffer` at frame `at` for `seconds` that falls by `decay` per second.
fn add_noise(buffer &audio.AudioBuffer, rng &audio.LCG, at i64, seconds f64, amp f64, decay f64) {
	rate :: f64(buffer.sample_rate)
	fall :: math.pow(decay, 1.0 / rate)
	gain := amp
	for frame in 0..i64(rate * seconds) {
		if at + frame >= buffer.pcm_frames {
			break
		}
		buffer.data[at + frame] += f32(f64(rng.next_f32()) * gain)
		gain *= fall
	}
}

// stop stops all clips of `session`.
fn (session &Session) stop() {
	for track in session.tracks {
		for clip in track.clips {
			clip.sound.stop()
		}
	}
}

// update_position updates the transport position from the engine time while a device plays `session`.
// update_position applies the mix and wraps at the loop end.
fn (session &Session) update_position() {
	session.position = session.locate_pos + session.engine.get_time() - session.locate_at
	if session.is_looping && session.position >= session.loop_end {
		session.locate(session.loop_begin)
	}
	session.apply_mix()
}

// free frees `session` with its clips and engine.
fn (session &Session) free() {
	for track in session.tracks {
		for clip in track.clips {
			clip.sound.free()
			clip.buffer.free()
		}
	}
	session.engine.free()
}

// Song is the example song of a `Session` with drums, bass, pad chords and a lead.
struct Song {
	bars       int
	length     i64 // frames
	drums      &Track
	bass       &Track
	pad        &Track
	lead       &Track
	drum_bar   &audio.AudioBuffer
	chords     []&audio.AudioBuffer
	basses     []&audio.AudioBuffer
	melody     &audio.AudioBuffer
	takes      []&audio.AudioBuffer
	mic_source audio.DataSource
	input      &audio.DataSourceNode
	recorder   &audio.RecorderNode
}

// new_song returns `bars` bars of the song in `session`. The session plays `length` frames of it.
fn new_song(session &Session, bars int, length i64) &Song {
	graph := session.engine.get_graph()
	beat :: session.beat
	bar :: beat * c_beats_per_bar
	eighth :: beat / 2
	// We use one buffer per instrument and bar
	drum_bar := new_buffer(session.rate, bar)
	rng := audio.LCG{}
	for beat_index in 0..c_beats_per_bar {
		at :: i64(beat_index) * beat
		if beat_index % 2 == 0 {
			add_kick(drum_bar, at)
		} else {
			add_noise(drum_bar, &rng, at, 0.2, 0.5, 0.0005)
			add_tone(drum_bar, .triangle, 190.0, at, beat / 2, 0.4, 0.001)
		}
		add_noise(drum_bar, &rng, at + eighth, 0.04, 0.2, 0.00001)
	}
	chords := []&audio.AudioBuffer{}
	basses := []&audio.AudioBuffer{}
	for bar_index in 0..bars {
		chord := new_buffer(session.rate, bar)
		for note in c_chords[bar_index] {
			add_tone(chord, .saw, note_freq(note), 0, bar, 0.08, 0.5)
		}
		chords << chord
		bass := new_buffer(session.rate, eighth)
		add_tone(bass, .square, note_freq(c_bass[bar_index]), 0, eighth, 0.35, 0.05)
		basses << bass
	}
	// drums on all bars, a bass line in eighths with fade outs and pad chords with fade in automation
	drums := session.add_track('drums', f32(0.1))
	bass := session.add_track('bass', f32(0.0))
	pad := session.add_track('pad', f32(0.4))
	for bar_index in 0..bars {
		at :: bar * i64(bar_index)
		session.add_clip(drums, drum_bar, at, 0, bar)
		for eighth_index in 0..8 {
			if eighth_index != 3 && eighth_index != 7 {
				note := session.add_clip(bass, basses[bar_index], at + eighth * i64(eighth_index), 0, eighth)
				note.fade_out = eighth / 4
			}
		}
		session.add_clip(pad, chords[bar_index], at, 0, bar)
	}
	pad.automation << AutomationPoint{
		time:  0
		value: f32(0.2)
	}
	pad.automation << AutomationPoint{
		time:  bar * 2
		value: f32(0.9)
	}
	pad.bus.set_pan(f32(-0.3))
	// lead track live melody "recording" instead of microphone for now
	melody := new_buffer(session.rate, length)
	for bar_index in 0..bars {
		for eighth_index in 0..8 {
			if c_melody[bar_index][eighth_index] != 0 {
				add_tone(melody, .triangle, note_freq(c_melody[bar_index][eighth_index]), bar * i64(bar_index) + eighth * i64(eighth_index), eighth, 0.5, 0.1)
			}
		}
	}
	lead := session.add_track('lead', f32(0.35))
	lead.bus.set_pan(f32(0.3))
	song := &Song{
		bars:     bars
		length:   length
		drums:    drums
		bass:     bass
		pad:      pad
		lead:     lead
		drum_bar: drum_bar
		chords:   chords
		basses:   basses
		melody:   melody
		takes:    []&audio.AudioBuffer{}
		input:    nil
		recorder: nil
	}
	song.mic_source = melody.data_source()
	song.input = graph.new_data_source_node(&song.mic_source) or { panic(err.msg()) }
	song.recorder = graph.new_recorder_node(0, int(length)) or { panic(err.msg()) }
	song.input.node.attach(song.recorder.node) or { panic(err.msg()) }
	song.recorder.is_enabled = false
	return song
}

// add_take adds the frames that the recorder of `song` recorded as a clip on the lead track at `punch_in`.
// add_take returns the clip, or `nil` if nothing was recorded.
fn (song &Song) add_take(session &Session, punch_in i64) &Clip {
	recorded :: song.recorder.ring.available_read()
	if recorded == 0 {
		return nil
	}
	take := audio.new_audio_buffer(channels: 2, sample_rate: session.rate, pcm_frames: i64(recorded)) or {
		panic(err.msg())
	}
	song.recorder.ring.read(take.data.data, recorded)
	song.takes << take
	clip := session.add_clip(song.lead, take, punch_in, 0, i64(recorded))
	clip.fade_in = session.beat / 8
	clip.fade_out = session.beat / 8
	return clip
}

// free frees the buffers of `song`.
fn (song &Song) free() {
	song.drum_bar.free()
	for buffer in song.chords {
		buffer.free()
	}
	for buffer in song.basses {
		buffer.free()
	}
	for buffer in song.takes {
		buffer.free()
	}
	song.chords.free()
	song.basses.free()
	song.takes.free()
	song.melody.free()
}
