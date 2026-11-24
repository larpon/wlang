// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A standalone 8-bit-style synth demo that opens a SDL3 audio device and plays a (short) melody, then exits.

libsdl :: $library './libSDL3.so'
libc :: $system_library 'libc'

// C backend (`-b c`): use the real SDL3 declarations + link the system SDL3.
$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

// ---------------- SDL bindings ----------------

@[foreign: libsdl; typedef]
struct SDL_AudioStream {}

enum SDL_AudioFormat {
	unknown = 0x0000 // Unspecified audio format
	u8      = 0x0008 // Unsigned 8-bit samples
	s8      = 0x8008 // Signed 8-bit samples
	s16le   = 0x8010 // Signed 16-bit samples, little-endian
	s16be   = 0x9010 // Signed 16-bit samples, big-endian
	s32le   = 0x8020 // 32-bit integer samples, little-endian
	s32be   = 0x9020 // 32-bit integer samples, big-endian
	f32le   = 0x8120 // 32-bit float samples, little-endian
	f32be   = 0x9120 // 32-bit float samples, big-endian
}

@[foreign: libsdl; typedef]
struct SDL_AudioSpec {
	format   SDL_AudioFormat
	channels int
	freq     int
}

init_audio :: u32(1 << 4)

fn SDL_Init(flags u32) bool $foreign libsdl
fn SDL_Quit() $foreign libsdl
fn SDL_GetTicks() u64 $foreign libsdl
fn SDL_Delay(ms u32) $foreign libsdl
fn SDL_OpenAudioDeviceStream(devid u32, spec &SDL_AudioSpec, cb &void, ud &void) &SDL_AudioStream $foreign libsdl
fn SDL_PutAudioStreamData(stream &SDL_AudioStream, buf &void, len int) bool $foreign libsdl
fn SDL_ResumeAudioStreamDevice(stream &SDL_AudioStream) bool $foreign libsdl
fn SDL_DestroyAudioStream(stream &SDL_AudioStream) $foreign libsdl

fn malloc(size int) &void $foreign libc
fn free(ptr &void) $foreign libc
fn rand() int $foreign libc

// ---------------- Synth ----------------

sample_rate :: 22050
audio_buf_samples :: 4096
audio_buf_bytes :: audio_buf_samples * 2
max_voices :: 6

sdl_audio_device_default_playback :: u32(0xFFFFFFFF)

wave_pulse :: 0
wave_triangle :: 1
wave_noise :: 2

struct Voice {
	active     bool
	waveform   int
	freq       f32
	freq_slide f32
	pulse_w    f32
	phase      f32
	amp        f32
	decay      f32
	life       f32
}

// fsigned returns a float in `[-1.0, 1.0)`, used only for the noise voice.
fn fsigned() f32 {
	r := rand()
	if r < 0 {
		r = -r
	}
	return f32(r % 100000) / 50000.0 - 1.0
}

fn audio_open() &SDL_AudioStream {
	spec := SDL_AudioSpec{
		format:   .s16le
		channels: 1
		freq:     sample_rate
	}
	stream := SDL_OpenAudioDeviceStream(sdl_audio_device_default_playback, &spec, nil, nil)
	if stream == nil {
		return nil
	}
	SDL_ResumeAudioStreamDevice(stream)
	return stream
}

fn (voices []Voice) pick() int {
	quietest := 0
	qamp := f32(1e9)
	for i := 0; i < voices.len; i++ {
		if !voices[i].active {
			return int(i)
		}
		if voices[i].amp < qamp {
			qamp = voices[i].amp
			quietest = i
		}
	}
	return quietest
}

fn (voices &[]Voice) play(waveform int, freq f32, slide f32, amp f32, decay f32, life f32, pw f32) {
	i :: voices.pick()
	voices[i].active = true
	voices[i].waveform = waveform
	voices[i].freq = freq
	voices[i].freq_slide = slide
	voices[i].pulse_w = pw
	voices[i].phase = 0.0
	voices[i].amp = amp
	voices[i].decay = decay
	voices[i].life = life
}

// audio_tick mixes `dt` seconds of audio from `voices` into `mix_buf`, converts to little-endian S16, hand it to SDL.
// Voice state is cached in f32 locals across the inner sample loop for speed.
fn audio_tick(stream &SDL_AudioStream, buf &void, mix_buf &[]f32, voices &[]Voice, dt f32) {
	if stream == nil {
		return
	}
	any_active := false
	for v := 0; v < voices.len; v++ {
		if voices[v].active {
			any_active = true
			break
		}
	}
	if !any_active {
		return
	}
	n := int(dt * f32(sample_rate))
	if n <= 0 {
		return
	}
	if n > audio_buf_samples {
		n = audio_buf_samples
	}
	inv_sr :: f32(1.0) / f32(sample_rate)

	for i := 0; i < n; i++ {
		mix_buf[i] = 0.0
	}

	for v := 0; v < voices.len; v++ {
		if !voices[v].active {
			continue
		}
		phase := voices[v].phase
		freq := voices[v].freq
		slide_step :: voices[v].freq_slide * inv_sr
		amp := voices[v].amp
		decay_step :: voices[v].decay * inv_sr
		life := voices[v].life
		pw :: voices[v].pulse_w
		wf :: voices[v].waveform

		for i := 0; i < n; i++ {
			phase = phase + freq * inv_sr
			if phase >= 1.0 {
				phase = phase - 1.0
			}
			s := f32(0.0)
			if wf == wave_pulse {
				if phase < pw {
					s = 1.0
				} else {
					s = -1.0
				}
			} else if wf == wave_triangle {
				if phase < 0.5 {
					s = phase * 4.0 - 1.0
				} else {
					s = 3.0 - phase * 4.0
				}
			} else {
				s = fsigned()
			}
			mix_buf[i] = mix_buf[i] + s * amp
			freq = freq + slide_step
			if freq < 20.0 {
				freq = 20.0
			}
			if freq > 8000.0 {
				freq = 8000.0
			}
			amp = amp - amp * decay_step
			life = life - inv_sr
			if life <= 0.0 || amp < 0.001 {
				break
			}
		}

		voices[v].phase = phase
		voices[v].freq = freq
		voices[v].amp = amp
		voices[v].life = life
		if life <= 0.0 || amp < 0.001 {
			voices[v].active = false
		}
	}

	for i := 0; i < n; i++ {
		m := mix_buf[i] * 0.22
		if m > 1.0 {
			m = 1.0
		}
		if m < -1.0 {
			m = -1.0
		}
		si :: int(m * 32000.0)
		bits :: si & 0xFFFF
		buf[i * 2] = bits & 0xFF
		buf[i * 2 + 1] = (bits >> 8) & 0xFF
	}
	SDL_PutAudioStreamData(stream, buf, n * 2)
}

// ---------------- Song ----------------
//
// The song is two tracks (lead + bass) expressed as parallel arrays of note frequency and duration in eighth-notes.
// At 132 BPM each eighth is ~0.227s and 24 eighths run for ~5.45s
//
// C - Am - F - G (rooted bass) under a C-major arpeggio lead.

bpm :: 132

// 0=C3 1=E3 2=F3 3=G3 4=A2 10=A4 11=C5 12=D5 13=E5 14=F5 15=G5 16=A5 17=B5 18=C6 19=D6 20=E6
fn note_freq(id int) f32 {
	return match id {
		0 { 130.81 }
		1 { 164.81 }
		2 { 174.61 }
		3 { 196.00 }
		4 { 110.00 }
		10 { 440.00 }
		11 { 523.25 }
		12 { 587.33 }
		13 { 659.25 }
		14 { 698.46 }
		15 { 783.99 }
		16 { 880.00 }
		17 { 987.77 }
		18 { 1046.50 }
		19 { 1174.66 }
		20 { 1318.51 }
		else { 0.0 }
	}
}

fn trigger_lead(voices []Voice, freq f32, eighths int, eighth_sec f32) {
	if freq <= 0.0 {
		return
	}
	life := f32(eighths) * eighth_sec * 0.95
	voices.play(wave_pulse, freq, 0.0, 0.40, 2.5, life, 0.5)
}

fn trigger_bass(voices []Voice, freq f32, eighths int, eighth_sec f32) {
	if freq <= 0.0 {
		return
	}
	life := f32(eighths) * eighth_sec * 0.98
	voices.play(wave_pulse, freq, 0.0, 0.45, 1.6, life, 0.125)
}

fn main() {
	if !SDL_Init(init_audio) {
		println('SDL_Init failed')
		return
	}

	stream := audio_open()
	if stream == nil {
		println('SDL_OpenAudioDeviceStream failed (no audio device?)')
		SDL_Quit()
		return
	}

	audio_buf := malloc(audio_buf_bytes)
	mix_buf := []f32{}
	for i := 0; i < audio_buf_samples; i++ {
		mix_buf << 0.0
	}
	voices := []Voice{}
	for i := 0; i < max_voices; i++ {
		voices << Voice{}
	}

	prime_samples :: sample_rate / 10
	prime_bytes :: prime_samples * 2
	for i := 0; i < prime_bytes; i++ {
		audio_buf[i] = 0
	}
	SDL_PutAudioStreamData(stream, audio_buf, prime_bytes)

	lead_notes :: [22]int{
		11, 13,
		15, 18,
		17, 15,
		13, 11,
		10, 11,
		13, 16,
		15, 13,
		11, 13,
		14, 16,
		18, 20,
		19, 18,
	}
	lead_durs :: [22]int{
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		1, 1,
		2, 4,
	}

	bass_notes :: [6]int{0, 3, 4, 1, 2, 3}
	bass_durs :: [6]int{4, 4, 4, 4, 4, 4}

	eighth_sec := f32(60.0) / f32(bpm) / 2.0
	song_end := f32(0)
	for i := 0; i < lead_durs.len; i++ {
		song_end = song_end + f32(lead_durs[i]) * eighth_sec
	}
	// Leave a little tail so the last note can ring out cleanly.
	stop_at :: song_end + 0.6

	lead_idx := 0
	lead_t := f32(0)
	bass_idx := 0
	bass_t := f32(0)

	start := SDL_GetTicks()
	last_tick := start

	println('playing...')

	for {
		now :: SDL_GetTicks()
		song_t :: f32(now - start) / 1000.0
		if song_t >= stop_at {
			break
		}

		for lead_idx < lead_notes.len && lead_t <= song_t {
			freq := note_freq(lead_notes[lead_idx])
			trigger_lead(voices, freq, lead_durs[lead_idx], eighth_sec)
			lead_t = lead_t + f32(lead_durs[lead_idx]) * eighth_sec
			lead_idx = lead_idx + 1
		}
		for bass_idx < bass_notes.len && bass_t <= song_t {
			freq := note_freq(bass_notes[bass_idx])
			trigger_bass(voices, freq, bass_durs[bass_idx], eighth_sec)
			bass_t = bass_t + f32(bass_durs[bass_idx]) * eighth_sec
			bass_idx = bass_idx + 1
		}

		dt_ms := now - last_tick
		if dt_ms > 50 {
			dt_ms = 50
		}
		last_tick = now
		dt := f32(dt_ms) / 1000.0

		audio_tick(stream, audio_buf, &mix_buf, &voices, dt)

		SDL_Delay(2)
	}

	println('done')

	SDL_DestroyAudioStream(stream)
	free(audio_buf)
	SDL_Quit()
}
