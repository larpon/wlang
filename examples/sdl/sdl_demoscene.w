// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// THE W DEMO - a small demoscene-like intro written in W using SDL3
//
// Features:
//  * A rotating 3D point cloud morphing between shapes
//  * A 3D starfield
//  * sine / scrolling copper bars and a classic sine text scroller
//  * A live / mixed chiptune soundtrack
//  * Compile-time execution where the compiler validates the demo parameters with $run/$if/$error before the program is allowed to build
//
// Controls:
//   SPACE : morph to the next shape now
//   ESC   : quit
//
// Knobs (checked at compile time!):
//   cmd/wlang -d points=900 run ...                            // more points
//   cmd/wlang -d points=9000 run ...                           // build FAIL on purpose
//   cmd/wlang -d bpm=140 run ...                               // faster soundtrack
//   cmd/wlang -d auto_quit=5 run ...                           // exit after N seconds
//
// NOTE: requires libSDL3.so at project root.

$import mem

libsdl :: $library './libSDL3.so'
libc :: $system_library 'libc'

$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

@[foreign: libsdl]
struct SDL_Window {}
@[foreign: libsdl]
struct SDL_Renderer {}
@[foreign: libsdl]
struct SDL_AudioStream {}

@[foreign: libsdl]
struct SDL_FRect {
	x f32
	y f32
	w f32
	h f32
}

enum SDL_AudioFormat {
	unknown = 0x0000
	s16le   = 0x8010
}

@[foreign: libsdl]
struct SDL_AudioSpec {
	format   SDL_AudioFormat
	channels int
	freq     int
}

// SDL_INIT_VIDEO (0x20) | SDL_INIT_AUDIO (0x10)
init_video_audio :: (1 << 5) | (1 << 4)

fn SDL_Init(flags u32) bool $foreign libsdl
fn SDL_Quit() $foreign libsdl
fn SDL_CreateWindowAndRenderer(title &char, w int, h int, flags u64, win &&SDL_Window, ren &&SDL_Renderer) bool $foreign libsdl
fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl
fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl
fn SDL_DestroyRenderer(renderer &SDL_Renderer) $foreign libsdl
fn SDL_SetRenderVSync(ren &SDL_Renderer, vsync int) bool $foreign libsdl
fn SDL_SetRenderDrawBlendMode(ren &SDL_Renderer, mode u32) bool $foreign libsdl
fn SDL_SetRenderScale(ren &SDL_Renderer, sx f32, sy f32) bool $foreign libsdl
fn SDL_GetTicks() u64 $foreign libsdl
fn SDL_PumpEvents() $foreign libsdl
fn SDL_PollEvent(event &void) bool $foreign libsdl
fn SDL_SetRenderDrawColor(ren &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl
fn SDL_RenderClear(ren &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderFillRect(ren &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl
fn SDL_RenderPresent(ren &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderDebugText(ren &SDL_Renderer, x f32, y f32, str &char) bool $foreign libsdl
fn SDL_GetKeyboardState(numkeys &int) &u8 $foreign libsdl

fn SDL_OpenAudioDeviceStream(devid u32, spec &SDL_AudioSpec, cb &void, ud &void) &SDL_AudioStream $foreign libsdl
fn SDL_PutAudioStreamData(stream &SDL_AudioStream, buf &void, len int) bool $foreign libsdl
fn SDL_GetAudioStreamQueued(stream &SDL_AudioStream) int $foreign libsdl
fn SDL_ResumeAudioStreamDevice(stream &SDL_AudioStream) bool $foreign libsdl
fn SDL_DestroyAudioStream(stream &SDL_AudioStream) $foreign libsdl

fn rand() int $foreign libc
fn srand(seed u32) $foreign libc

// SDL_EVENT_QUIT == 0x100 (little endian bytes 0x00 0x01)
event_quit_b0 :: 0
event_quit_b1 :: 1

// SDL_BLENDMODE_BLEND = 1 enables alpha blending
blend_alpha :: 1

// SDL3 scancodes
key_space :: 44
key_escape :: 41

// TODO: get value of this from SDL?
sdl_audio_device_default_playback :: u32(0xFFFFFFFF)

fn to_int(n int) int {
	return n
}

fn eighth_len(b int) f32 {
	return 30.0 / f32(b)
}

$println('[compile time] W is validating the demo parameters...')

points_wanted :: $if @d.points { @d.points } $else { 320 }
points :: $run to_int(points_wanted)

$if points > 1500 {
	$error('demo: that many points will probably not hit 60 FPS. Use 1500 or fewer with -d points=N')
}

$if points < 24 {
	$error('demo: fewer than 24 points is not much of a demo. Use more with -d points=N')
}

bpm_wanted :: $if @d.bpm { @d.bpm } $else { 125 }
bpm :: $run to_int(bpm_wanted)

$if bpm > 240 {
	$error('demo: few, if any, can dance that fast. Use -d bpm=240 or less')
}

$if bpm < 60 {
	$error('demo: people will fall asleep. Use -d bpm=60 or more')
}

eighth_sec :: $run eighth_len(bpm)

$println('[compile time] approved: ${points} points at ${bpm} BPM')

$if @backend.vm {
	$println('[compile time] note that running this example on the software VM may require a production build of the W VM...')
}

pi :: f32(3.1415927)
twopi :: f32(6.2831853)
halfpi :: f32(1.5707963)

fn sinf_approx(x f32) f32 {
	v := x
	for v > pi {
		v = v - twopi
	}
	for v < -pi {
		v = v + twopi
	}
	x2 := v * v
	return v * (1.0 - x2 * (0.16666667 - x2 * (0.00833333 - x2 * 0.00019841)))
}

fn cosf_approx(x f32) f32 {
	return sinf_approx(x + halfpi)
}

fn iabs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

// frand returns a float in `[0.0, 1.0)`.
fn frand() f32 {
	return f32(iabs(rand()) % 100000) / 100000.0
}

// fsigned returns a float in `[-1.0, 1.0)`.
fn fsigned() f32 {
	return frand() * 2.0 - 1.0
}

fn u8_clamp(x int) u8 {
	v := x
	if v < 0 {
		v = 0
	}
	if v > 255 {
		v = 255
	}
	return u8(v)
}

win_w :: 800
win_h :: 600
center_x :: f32(400)
center_y :: f32(280)
fov :: f32(460)
cloud_scale :: f32(170)

shape_count :: 4
scene_len :: f32(7.0)
morph_len :: f32(1.4)

title :: 'THE W DEMO'
subtitle :: 'A DEMOSCENE-LIKE INTRO WRITTEN IN W'
scroll_text :: 'HELLO!   THIS IS W -- A SMALL SYSTEMS LANGUAGE WITH A BYTECODE VM, A C99 BACKEND, MANUAL MEMORY MANAGEMENT AND AN IMPLICIT ALLOCATOR CONTEXT...   EVERYTHING YOU SEE AND HEAR IS MIXED LIVE...   THE COMPILER ITSELF APPROVED THIS DEMO AT COMPILE TIME -- TRY  -d points=9000  AND WATCH THE BUILD FAIL...   PRESS SPACE TO MORPH -- ESC TO QUIT...   GREETINGS TO THE W CREW!          '

struct P3 {
	x f32
	y f32
	z f32
}

logo_rows :: 8
logo_cols :: 11
logo_bitmap :: [logo_rows]string{
	'X.........X',
	'X.........X',
	'X.........X',
	'X.........X',
	'X....X....X',
	'X...X.X...X',
	'X..X...X..X',
	'.XX.....XX.',
}

fn count_logo_cells() int {
	n := 0
	for r := 0; r < logo_rows; r++ {
		row := logo_bitmap[r]
		for c := 0; c < logo_cols; c++ {
			if row.at(c) == 88 { // 'X'
				n = n + 1
			}
		}
	}
	return n
}

fn fill_logo(pts []P3) {
	cells := count_logo_cells()
	for i := 0; i < points; i++ {
		want := i % cells
		seen := 0
		for r := 0; r < logo_rows; r++ {
			row := logo_bitmap[r]
			for c := 0; c < logo_cols; c++ {
				if row.at(c) == 88 {
					if seen == want {
						jx := fsigned() * 0.45
						jy := fsigned() * 0.45
						pts << P3{
							x: (f32(c) + jx - 5.0) * 0.185
							y: (f32(r) + jy - 3.5) * 0.21
							z: fsigned() * 0.16
						}
					}
					seen = seen + 1
				}
			}
		}
	}
}

fn fill_sphere(pts []P3) {
	for i := 0; i < points; i++ {
		lat := (f32(i) + 0.5) / f32(points) * pi
		lon := f32(i) * 2.39996
		r := sinf_approx(lat)
		pts << P3{
			x: r * cosf_approx(lon) * 0.85
			y: cosf_approx(lat) * 0.85
			z: r * sinf_approx(lon) * 0.85
		}
	}
}

fn fill_torus(pts []P3) {
	for i := 0; i < points; i++ {
		u := f32(i) * twopi * 10.0 / f32(points)
		v := f32(i) * 2.39996
		ring := 0.62 + 0.3 * cosf_approx(v)
		pts << P3{
			x: ring * cosf_approx(u)
			y: 0.3 * sinf_approx(v)
			z: ring * sinf_approx(u)
		}
	}
}

fn fill_helix(pts []P3) {
	for i := 0; i < points; i++ {
		t := f32(i) / f32(points)
		ang := t * 3.0 * twopi
		if i % 2 == 1 {
			ang = ang + pi
		}
		pts << P3{
			x: cosf_approx(ang) * 0.55
			y: (t - 0.5) * 1.9
			z: sinf_approx(ang) * 0.55
		}
	}
}

// point colors: W logo gold, sphere cyan, torus magenta, helix green.
shape_r :: [shape_count]u8{u8(255), u8(80), u8(255), u8(110)}
shape_g :: [shape_count]u8{u8(200), u8(190), u8(100), u8(255)}
shape_b :: [shape_count]u8{u8(60), u8(255), u8(220), u8(140)}

fn ease(p f32) f32 {
	v := p
	if v < 0.0 {
		v = 0.0
	}
	if v > 1.0 {
		v = 1.0
	}
	return v * v * (3.0 - 2.0 * v)
}

fn lerp(a f32, b f32, m f32) f32 {
	return a + (b - a) * m
}

fn draw_cloud(ren &SDL_Renderer, all_pts []P3, from int, to int, m f32, t f32, pulse f32) {
	ay := t * 0.8
	ax := sinf_approx(t * 0.31) * 0.5
	sy := sinf_approx(ay)
	cy := cosf_approx(ay)
	sx := sinf_approx(ax)
	cx := cosf_approx(ax)
	scale := cloud_scale * (1.0 + pulse * 0.05)

	cr := f32(lerp(f32(shape_r[from]), f32(shape_r[to]), m))
	cg := f32(lerp(f32(shape_g[from]), f32(shape_g[to]), m))
	cb := f32(lerp(f32(shape_b[from]), f32(shape_b[to]), m))

	fo := from * points
	to_o := to * points
	for i := 0; i < points; i++ {
		px := lerp(all_pts[fo + i].x, all_pts[to_o + i].x, m)
		py := lerp(all_pts[fo + i].y, all_pts[to_o + i].y, m)
		pz := lerp(all_pts[fo + i].z, all_pts[to_o + i].z, m)

		// Rotate around Y, then X
		rx := px * cy + pz * sy
		rz := pz * cy - px * sy
		ry := py * cx - rz * sx
		rz = rz * cx + py * sx

		zs := rz * scale
		persp := fov / (fov + zs)
		screen_x := center_x + rx * scale * persp
		screen_y := center_y + ry * scale * persp

		depth := (1.0 - zs / cloud_scale) * 0.5 // 0 far .. 1 near
		size := 1.5 + depth * 2.6 + pulse * 0.7
		bright := 0.45 + depth * 0.55
		draw_r := u8_clamp(int(cr * bright))
		draw_g := u8_clamp(int(cg * bright))
		draw_b := u8_clamp(int(cb * bright))
		SDL_SetRenderDrawColor(ren, draw_r, draw_g, draw_b, 255)
		rect := SDL_FRect{
			x: screen_x - size * 0.5
			y: screen_y - size * 0.5
			w: size
			h: size
		}
		SDL_RenderFillRect(ren, rect)
	}
}

max_stars :: 130

struct Star {
	x f32
	y f32
	z f32
}

fn init_stars(stars []Star) {
	for i := 0; i < stars.len; i++ {
		stars[i].x = fsigned()
		stars[i].y = fsigned()
		stars[i].z = 0.06 + frand() * 0.94
	}
}

fn update_and_draw_stars(ren &SDL_Renderer, stars []Star, dt f32) {
	for i := 0; i < stars.len; i++ {
		stars[i].z = stars[i].z - dt * 0.22
		if stars[i].z < 0.05 {
			stars[i].x = fsigned()
			stars[i].y = fsigned()
			stars[i].z = 1.0
		}
		z := stars[i].z
		screen_x := center_x + stars[i].x / z * 300.0
		screen_y := f32(win_h) * 0.5 + stars[i].y / z * 240.0
		if screen_x < 0.0 || screen_x > f32(win_w) || screen_y < 0.0 || screen_y > f32(win_h) {
			stars[i].x = fsigned()
			stars[i].y = fsigned()
			stars[i].z = 1.0
			continue
		}
		bright := u8_clamp(int((1.0 - z) * 235.0) + 20)
		size := 1.0 + (1.0 - z) * 1.8
		SDL_SetRenderDrawColor(ren, bright, bright, bright, 255)
		rect := SDL_FRect{x: screen_x, y: screen_y, w: size, h: size}
		SDL_RenderFillRect(ren, rect)
	}
}

copper_bars :: 3
copper_slices :: 14
copper_slice_h :: f32(4)

copper_r :: [copper_bars]int{255, 60, 190}
copper_g :: [copper_bars]int{70, 130, 80}
copper_b :: [copper_bars]int{60, 255, 255}

fn draw_copper_bars(ren &SDL_Renderer, t f32, pulse f32) {
	for k := 0; k < copper_bars; k++ {
		fk := f32(k)
		bar_y := 300.0 + sinf_approx(t * (0.9 + fk * 0.23) + fk * 2.1) * 225.0
		glow := 0.55 + pulse * 0.45
		for s := 0; s < copper_slices; s++ {
			// Triangle intensity profile: bright core, dark edges
			d := iabs(s * 2 - (copper_slices - 1))
			inten := (1.0 - f32(d) / f32(copper_slices)) * glow
			cr := u8_clamp(int(f32(copper_r[k]) * inten))
			cg := u8_clamp(int(f32(copper_g[k]) * inten))
			cb := u8_clamp(int(f32(copper_b[k]) * inten))
			SDL_SetRenderDrawColor(ren, cr, cg, cb, 255)
			rect := SDL_FRect{
				x: 0.0
				y: bar_y + f32(s) * copper_slice_h - f32(copper_slices) * copper_slice_h * 0.5
				w: f32(win_w)
				h: copper_slice_h
			}
			SDL_RenderFillRect(ren, rect)
		}
	}
}

scroll_speed :: f32(95)
scroll_y :: f32(272)
scroll_char_w :: f32(9)

fn draw_scroller(ren &SDL_Renderer, char_buf &u8, scroll_t f32, t f32) f32 {
	SDL_SetRenderScale(ren, 2.0, 2.0)
	head_x := 410.0 - scroll_t * scroll_speed
	total_w := f32(scroll_text.len) * scroll_char_w
	for i := 0; i < int(scroll_text.len); i++ {
		char_x := head_x + f32(i) * scroll_char_w
		if char_x < -10.0 || char_x > 405.0 {
			continue
		}
		b := scroll_text.at(i)
		if b == 32 { // space
			continue
		}
		char_y := scroll_y + sinf_approx(t * 2.1 + char_x * 0.05) * 9.0
		char_buf[0] = b
		one := string{
			str: char_buf
			len: 1
		}

		SDL_SetRenderDrawColor(ren, 30, 20, 60, 255)
		SDL_RenderDebugText(ren, char_x + 1.0, char_y + 1.0, one.str)
		SDL_SetRenderDrawColor(ren, 255, 245, 190, 255)
		SDL_RenderDebugText(ren, char_x, char_y, one.str)
	}
	SDL_SetRenderScale(ren, 1.0, 1.0)

	if head_x + total_w < -10.0 {
		return 0.0
	}
	return scroll_t
}

fn draw_titles(ren &SDL_Renderer, info string) {
	SDL_SetRenderScale(ren, 2.0, 2.0)
	SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
	SDL_RenderDebugText(ren, 200.0 - f32(title.len) * 4.0, 12.0, title.str)
	SDL_SetRenderScale(ren, 1.0, 1.0)
	SDL_SetRenderDrawColor(ren, 160, 170, 230, 255)
	SDL_RenderDebugText(ren, center_x - f32(subtitle.len) * 4.0, 44.0, subtitle.str)
	SDL_SetRenderDrawColor(ren, 110, 120, 180, 255)
	SDL_RenderDebugText(ren, center_x - f32(info.len) * 4.0, 58.0, info.str)
}

sample_rate :: 22050
audio_buf_samples :: 4096
// Keep ~125ms of S16 mono queued so frame jitter never underruns the device
audio_target_queue_bytes :: sample_rate / 8 * 2
audio_buf_bytes :: audio_buf_samples * 2
max_voices :: 8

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

fn audio_open() &SDL_AudioStream {
	spec := SDL_AudioSpec{
		format:   .s16le
		channels: 1
		freq:     sample_rate
	}
	stream := SDL_OpenAudioDeviceStream(sdl_audio_device_default_playback, spec, nil, nil)
	if stream == nil {
		eprintln('Audio stream failed to open, running silent')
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

fn (voices []Voice) play(waveform int, freq f32, slide f32, amp f32, decay f32, life f32, pw f32) {
	i := voices.pick()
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

fn mix_block(mix_buf []f32, voices []Voice, off int, cnt int) {
	end := off + cnt
	for i := off; i < end; i++ {
		mix_buf[i] = 0.0
	}
	inv_sr := f32(1.0) / f32(sample_rate)

	for v := 0; v < voices.len; v++ {
		if !voices[v].active {
			continue
		}
		phase := voices[v].phase
		freq := voices[v].freq
		slide_step := voices[v].freq_slide * inv_sr
		amp := voices[v].amp
		decay_step := voices[v].decay * inv_sr
		life := voices[v].life
		pw := voices[v].pulse_w
		wf := voices[v].waveform

		for i := off; i < end; i++ {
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
			if life > 0.0 {
				amp = amp - amp * decay_step
				life = life - inv_sr
			} else {
				// ~4ms release ramp
				amp = amp * 0.93
			}
			if amp < 0.001 {
				amp = 0.0
				break
			}
		}

		voices[v].phase = phase
		voices[v].freq = freq
		voices[v].amp = amp
		voices[v].life = life
		if amp < 0.001 {
			voices[v].active = false
		}
	}
}

fn audio_tick(stream &SDL_AudioStream, buf &void, mix_buf []f32, voices []Voice, song &Song) {
	if stream == nil {
		return
	}
	queued := SDL_GetAudioStreamQueued(stream)
	n := (audio_target_queue_bytes - queued) / 2
	if n <= 0 {
		return
	}
	if n > audio_buf_samples {
		n = audio_buf_samples
	}

	off := 0
	for off < n {
		if song.sample_pos == song.next_sample {
			trigger_step(voices, song.step)
			if song.step % 2 == 0 {
				song.beat_hits = song.beat_hits + 1
			}
			song.step = (song.step + 1) % song_steps
			song.next_sample = song.next_sample + eighth_samples
		}
		chunk := n - off
		until_next := song.next_sample - song.sample_pos
		if chunk > until_next {
			chunk = until_next
		}
		mix_block(mix_buf, voices, off, chunk)
		off = off + chunk
		song.sample_pos = song.sample_pos + chunk
	}

	for i := 0; i < n; i++ {
		m := mix_buf[i] * 0.22
		if m > 1.0 {
			m = 1.0
		}
		if m < -1.0 {
			m = -1.0
		}
		si := int(m * 32000.0)
		bits := si & 0xFFFF
		buf[i * 2] = bits & 0xFF
		buf[i * 2 + 1] = (bits >> 8) & 0xFF
	}
	SDL_PutAudioStreamData(stream, buf, n * 2)
}

// ---------------- Song ----------------
//
// A 4-bar loop of 8 eighths per bar: Am - F - C - G.
// Pumping bass roots, an arpeggio lead and a noise hi-hat

song_steps :: 32

eighth_samples :: 30 * sample_rate / bpm

struct Song {
	step        int
	next_sample int
	sample_pos  int
	beat_hits   int
}

// Bass root per bar: A2, F2, C3, G2
bass_roots :: [4]f32{110.0, 87.31, 130.81, 98.0}

// Lead chord tones, 4 per bar: Am, F, C, G
lead_tones :: [16]f32{
	440.0, 523.25, 659.25, 880.0,
	349.23, 440.0, 523.25, 698.46,
	523.25, 659.25, 783.99, 1046.5,
	392.0, 493.88, 587.33, 783.99,
}

// Arpeggio index into the bar's chord tones per eighth
arp_pattern :: [8]int{0, 1, 2, 3, 2, 3, 1, 2}

fn trigger_step(voices []Voice, step int) {
	bar := (step / 8) % 4
	eighth := step % 8

	voices.play(wave_pulse, bass_roots[bar], 0.0, 0.5, 9.0, eighth_sec * 0.9, 0.125)

	tone := lead_tones[bar * 4 + arp_pattern[eighth]]
	voices.play(wave_pulse, tone, 0.0, 0.32, 5.0, eighth_sec * 0.85, 0.5)

	if eighth == 0 {
		voices.play(wave_triangle, bass_roots[bar] * 0.5, 0.0, 0.65, 3.0, eighth_sec * 3.5, 0.5)
	}

	if eighth % 2 == 0 {
		voices.play(wave_noise, 0.0, 0.0, 0.16, 40.0, 0.05, 0.5)
	} else {
		voices.play(wave_noise, 0.0, 0.0, 0.09, 50.0, 0.035, 0.5)
	}
}

fn main() {
	if !SDL_Init(init_video_audio) {
		panic('SDL_Init failed')
		return
	}

	win :&SDL_Window: nil
	ren :&SDL_Renderer: nil
	if !SDL_CreateWindowAndRenderer(title.str, win_w, win_h, 0, &win, &ren) {
		panic('SDL_CreateWindowAndRenderer failed')
		return
	}
	SDL_ShowWindow(win)

	$if @d.auto_quit {
		SDL_SetRenderVSync(ren, 0)
	} $else {
		SDL_SetRenderVSync(ren, 1)
	}
	SDL_SetRenderDrawBlendMode(ren, blend_alpha)

	srand(u32(SDL_GetTicks()))

	all_pts := []P3{cap: points * shape_count}
	fill_logo(all_pts)
	fill_sphere(all_pts)
	fill_torus(all_pts)
	fill_helix(all_pts)

	stars := []Star{}
	for i := 0; i < max_stars; i++ {
		stars << Star{}
	}
	init_stars(stars)

	buffers := mem.make_arena(audio_buf_bytes + 1024)
	balloc := buffers.allocator()

	audio_stream := audio_open()
	audio_buf := balloc.alloc(u64(audio_buf_bytes))
	mix_buf := []f32{}
	for i := 0; i < audio_buf_samples; i++ {
		mix_buf << 0.0
	}
	voices := []Voice{}
	for i := 0; i < max_voices; i++ {
		voices << Voice{}
	}

	event_buf := balloc.alloc(256)
	// One glyph + NUL scratch for the scroller
	char_buf := &u8(balloc.alloc(2))
	char_buf[1] = 0

	info := 'POINTS: ${points}   BPM: ${bpm}   -- BOTH APPROVED BY THE COMPILER AT COMPILE TIME'

	keys := SDL_GetKeyboardState(nil)
	should_quit := false
	prev_space := false

	shape_idx := 0
	scene_t0 := f32(0)
	scroll_t0 := f32(0)
	song := &Song{}
	pulse := f32(0)

	defer {
		if audio_stream != nil {
			SDL_DestroyAudioStream(audio_stream)
		}
		buffers.free()

		all_pts.free()
		stars.free()
		mix_buf.free()
		voices.free()

		SDL_DestroyRenderer(ren)
		SDL_DestroyWindow(win)
		SDL_Quit()
	}

	start_ticks := SDL_GetTicks()
	last_tick := start_ticks

	for {
		now := SDL_GetTicks()
		$if @d.auto_quit {
			if f32(now - start_ticks) >= f32(@d.auto_quit) * 1000.0 {
				break
			}
		}
		dt_ms := now - last_tick
		if dt_ms < 1 {
			dt_ms = 1
		}
		if dt_ms > 50 {
			dt_ms = 50
		}
		last_tick = now
		dt := f32(dt_ms) / 1000.0
		t := f32(now - start_ticks) / 1000.0

		SDL_PumpEvents()
		for SDL_PollEvent(event_buf) {
			if event_buf[0] == event_quit_b0 && event_buf[1] == event_quit_b1 {
				should_quit = true
			}
		}
		if should_quit || keys[key_escape] > 0 {
			break
		}

		space_now := keys[key_space] > 0
		space_pressed := space_now && !prev_space
		prev_space = space_now

		scene_t := t - scene_t0
		if space_pressed || scene_t >= scene_len {
			shape_idx = (shape_idx + 1) % shape_count
			scene_t0 = t
			scene_t = 0.0
		}
		morph := f32(0)
		if scene_t > scene_len - morph_len {
			morph = ease((scene_t - (scene_len - morph_len)) / morph_len)
		}
		next_idx := (shape_idx + 1) % shape_count

		if audio_stream == nil {
			for int(t * f32(sample_rate)) >= song.next_sample {
				if song.step % 2 == 0 {
					song.beat_hits = song.beat_hits + 1
				}
				song.step = (song.step + 1) % song_steps
				song.next_sample = song.next_sample + eighth_samples
			}
		}

		audio_tick(audio_stream, audio_buf, mix_buf, voices, song)

		if song.beat_hits > 0 {
			song.beat_hits = 0
			pulse = 1.0
		}
		pulse = pulse - dt * 3.2
		if pulse < 0.0 {
			pulse = 0.0
		}

		SDL_SetRenderDrawColor(ren, 6, 6, 18, 255)
		SDL_RenderClear(ren)

		draw_copper_bars(ren, t, pulse)
		update_and_draw_stars(ren, stars, dt)
		draw_cloud(ren, all_pts, shape_idx, next_idx, morph, t, pulse)
		scroll_t0 = t - draw_scroller(ren, char_buf, t - scroll_t0, t)
		draw_titles(ren, info)

		SDL_RenderPresent(ren)
	}
}
