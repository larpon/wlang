// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
//
// NEON WARP - a twin-stick -like arena shooter written in W.
//
// Survive the alien swarm!
//
// Controls:
//   WASD          : move ship
//   MOUSE + LMB   : aim and fire (or ARROW KEYS to aim and fire)
//   RMB / SPACE   : smart bomb
//   P             : pause
//   ENTER         : start / restart
//   ESC           : quit
//
// Enemies:
//   blue diamond  : seeker
//   purple wheel  : wanderer
//   green square  : splitter
//   vortex        : black hole
//
// Try: wlang -b c run neon_warp.w
// Build: wlang -prod -o neon_warp neon_warp.w
$import mem
$import math
$import os.input
$import rand
$import sdl

pi :: f32(math.pi)
two_pi :: f32(math.two_pi)
half_pi :: f32(math.half_pi)

trig_n :: 1024
trig_mask :: 1023

fn make_sin_table() [trig_n]f32 {
	t := [trig_n]f32{}
	for i := 0; i < trig_n; i++ {
		t[i] = math.sinf(f32(i) * two_pi / f32(trig_n))
	}
	return t
}

sin_table :: $run make_sin_table()

$println('[compile time] NEON WARP: made a ${trig_n} entry sine table')

fn tsin(a f32) f32 {
	return sin_table[int(a * (f32(trig_n) / two_pi)) & trig_mask]
}

fn tcos(a f32) f32 {
	return tsin(a + half_pi)
}

fn absf(x f32) f32 {
	return if x < 0.0 { -x } else { x }
}

fn clampf(v f32, lo f32, hi f32) f32 {
	return if v < lo { lo } else if v > hi { hi } else { v }
}

fn clampi(v int, lo int, hi int) int {
	return if v < lo { lo } else if v > hi { hi } else { v }
}

fn frand() f32 {
	return rand.get_current_rng().f32()
}

fn frange(lo f32, hi f32) f32 {
	return lo + (hi - lo) * frand()
}

// TODO: move/use VecX types via math.vec

struct Vec2 {
	x f32
	y f32
}

win_w :: 1024
win_h :: 768
arena_x0 :: f32(10)
arena_y0 :: f32(10)
arena_x1 :: f32(1014)
arena_y1 :: f32(758)

struct Gfx {
	ren      &sdl.Renderer
	offset_x f32
	offset_y f32
}

fn (gx &Gfx) color(r int, g int, b int) {
	sdl.set_render_draw_color(gx.ren, u8(clampi(r, 0, 255)), u8(clampi(g, 0, 255)), u8(clampi(b, 0, 255)), 255)
}

fn (gx &Gfx) line(x1 f32, y1 f32, x2 f32, y2 f32) {
	sdl.render_line(gx.ren, x1 + gx.offset_x, y1 + gx.offset_y, x2 + gx.offset_x, y2 + gx.offset_y)
}

fn (gx &Gfx) glow(x1 f32, y1 f32, x2 f32, y2 f32, r int, g int, b int) {
	gx.color(r / 4, g / 4, b / 4)
	gx.line(x1 - 1.5, y1, x2 - 1.5, y2)
	gx.line(x1 + 1.5, y1, x2 + 1.5, y2)
	gx.line(x1, y1 - 1.5, x2, y2 - 1.5)
	gx.line(x1, y1 + 1.5, x2, y2 + 1.5)
	gx.color(r, g, b)
	gx.line(x1, y1, x2, y2)
}

fn (gx &Gfx) circle(x f32, y f32, rad f32, segs int, r int, g int, b int) {
	step :: two_pi / f32(segs)
	px := x + rad
	py := y
	for i := 1; i <= segs; i++ {
		a := f32(i) * step
		nx := x + tcos(a) * rad
		ny := y + tsin(a) * rad
		gx.glow(px, py, nx, ny, r, g, b)
		px = nx
		py = ny
	}
}

fn (gx &Gfx) text(x f32, y f32, s string, scale f32, r int, g int, b int) {
	sdl.set_render_scale(gx.ren, scale, scale)
	sx := (x + gx.offset_x) / scale
	sy := (y + gx.offset_y) / scale
	o := f32(1.2) / scale
	gx.color(r / 4, g / 4, b / 4)
	sdl.render_debug_text(gx.ren, sx - o, sy, s.str)
	sdl.render_debug_text(gx.ren, sx + o, sy, s.str)
	sdl.render_debug_text(gx.ren, sx, sy - o, s.str)
	sdl.render_debug_text(gx.ren, sx, sy + o, s.str)
	gx.color(r, g, b)
	sdl.render_debug_text(gx.ren, sx, sy, s.str)
	sdl.set_render_scale(gx.ren, 1.0, 1.0)
}

fn (gx &Gfx) text_center(cx f32, y f32, s string, scale f32, r int, g int, b int) {
	gx.text(cx - f32(s.len) * 4.0 * scale, y, s, scale, r, g, b)
}

fn (gx &Gfx) text_right(right f32, y f32, s string, scale f32, r int, g int, b int) {
	gx.text(right - f32(s.len) * 8.0 * scale, y, s, scale, r, g, b)
}

outline_ship :: 0
outline_diamond :: 1
outline_wheel :: 2
outline_square :: 3
outline_inner :: 4

outline_start :: [5]int{0, 4, 8, 20, 24}
outline_len :: [5]int{4, 4, 12, 4, 4}
outline_points :: [56]f32{
	16, 0, -10, -10, -5, 0, -10, 10, // ship
	0, -15, 11, 0, 0, 15, -11, 0, // diamond
	0, 0, 13, 0, 13, -13, 0, 0, 0, 13, 13, 13, 0, 0, -13, 0, -13, 13, 0, 0, 0, -13, -13, -13, // wheel
	-12, -12, 12, -12, 12, 12, -12, 12, // square
	0, -9, 9, 0, 0, 9, -9, 0, // inner diamond
}

fn (gx &Gfx) outline(o int, x f32, y f32, ang f32, sx f32, sy f32, r int, g int, b int) {
	c := tcos(ang)
	sn := tsin(ang)
	start :: outline_start[o]
	n := outline_len[o]
	for i := 0; i < n; i++ {
		a :: (start + i) * 2
		bi :: (start + (i + 1) % n) * 2
		ax :: outline_points[a] * sx
		ay :: outline_points[a + 1] * sy
		bx :: outline_points[bi] * sx
		by :: outline_points[bi + 1] * sy
		gx.glow(x + ax * c - ay * sn, y + ax * sn + ay * c, x + bx * c - by * sn, y + bx * sn + by * c, r, g, b)
	}
}

fn draw_crosshair(gx &Gfx, cx f32, cy f32) {
	gx.circle(cx, cy, 9.0, 12, 140, 140, 170)
	gx.color(200, 200, 230)
	gx.line(cx - 14.0, cy, cx - 5.0, cy)
	gx.line(cx + 5.0, cy, cx + 14.0, cy)
	gx.line(cx, cy - 14.0, cx, cy - 5.0)
	gx.line(cx, cy + 5.0, cx, cy + 14.0)
}

grid_cols :: 33
grid_rows :: 25
grid_space :: f32(32)
grid_home_pull :: f32(70)
grid_neighbour_pull :: f32(260)
grid_damp :: f32(0.975)

struct GridPt {
	x      f32
	y      f32
	vx     f32
	vy     f32
	home_x f32
	home_y f32
}

fn grid_init(grid &[]GridPt) {
	for r := 0; r < grid_rows; r++ {
		for c := 0; c < grid_cols; c++ {
			x :: f32(c) * grid_space
			y :: f32(r) * grid_space
			grid << GridPt{
				x:      x
				y:      y
				home_x: x
				home_y: y
			}
		}
	}
}

fn grid_push(grid []GridPt, cx f32, cy f32, strength f32, radius f32) {
	c0 :: clampi(int((cx - radius) / grid_space), 1, grid_cols - 2)
	c1 :: clampi(int((cx + radius) / grid_space) + 1, 1, grid_cols - 2)
	r0 :: clampi(int((cy - radius) / grid_space), 1, grid_rows - 2)
	r1 :: clampi(int((cy + radius) / grid_space) + 1, 1, grid_rows - 2)
	rr :: radius * radius
	for r := r0; r <= r1; r++ {
		for c := c0; c <= c1; c++ {
			p := &grid[r * grid_cols + c]
			dx :: p.x - cx
			dy :: p.y - cy
			d2 := dx * dx + dy * dy
			if d2 < rr {
				d :: math.sqrtf(d2) + 0.01
				f :: strength * (1.0 - d / radius)
				p.vx += dx / d * f
				p.vy += dy / d * f
			}
		}
	}
}

fn grid_step(grid &[]GridPt, dt f32) {
	for r := 1; r < grid_rows - 1; r++ {
		for c := 1; c < grid_cols - 1; c++ {
			i := r * grid_cols + c
			p := &grid[i]
			l :: &grid[i - 1]
			rt :: &grid[i + 1]
			u :: &grid[i - grid_cols]
			d :: &grid[i + grid_cols]
			dx := p.x - p.home_x
			dy := p.y - p.home_y
			// how far the neighbours are off their home, on average
			nx :: (l.x - l.home_x + rt.x - rt.home_x + u.x - u.home_x + d.x - d.home_x) * 0.25
			ny :: (l.y - l.home_y + rt.y - rt.home_y + u.y - u.home_y + d.y - d.home_y) * 0.25
			p.vx = (p.vx + (-grid_home_pull * dx + grid_neighbour_pull * (nx - dx)) * dt) * grid_damp
			p.vy = (p.vy + (-grid_home_pull * dy + grid_neighbour_pull * (ny - dy)) * dt) * grid_damp
		}
	}
	for i := 0; i < grid.len; i++ {
		grid[i].x += grid[i].vx * dt
		grid[i].y += grid[i].vy * dt
	}
}

fn grid_seg(gx &Gfx, a &GridPt, b &GridPt, major bool, tint f32) {
	s :: absf(a.x - a.home_x) + absf(a.y - a.home_y) + absf(b.x - b.home_x) + absf(b.y - b.home_y)
	e :: clampf(s * 0.016, 0.0, 1.0)
	m := if major { f32(1.7) } else { f32(1.0) }
	cr := int((14.0 + tint * 16.0 + e * 70.0) * m)
	cg := int((18.0 + e * 55.0) * m)
	cb := int((52.0 + e * 105.0) * m)
	if e > 0.6 {
		gx.glow(a.x, a.y, b.x, b.y, cr, cg, cb)
	} else {
		gx.color(cr, cg, cb)
		gx.line(a.x, a.y, b.x, b.y)
	}
}

fn grid_draw(gx &Gfx, grid []GridPt, tint f32) {
	for r := 0; r < grid_rows; r++ {
		for c := 0; c < grid_cols; c++ {
			i :: r * grid_cols + c
			if c + 1 < grid_cols {
				grid_seg(gx, &grid[i], &grid[i + 1], r % 4 == 0, tint)
			}
			if r + 1 < grid_rows {
				grid_seg(gx, &grid[i], &grid[i + grid_cols], c % 4 == 0, tint)
			}
		}
	}
}

sample_rate :: 22050
audio_buf_samples :: 4096

audio_target_queue_bytes :: sample_rate / 10 * 2
audio_buf_bytes :: audio_buf_samples * 2
max_voices :: 24

wave_pulse :: 0
wave_triangle :: 1
wave_noise :: 2

struct Voice {
	is_active          bool
	waveform           int
	freq               f32
	freq_slide_per_sec f32
	pulse_width        f32
	phase              f32
	amp                f32
	decay              f32
	sustain_left       f32
}

fn audio_open() &sdl.AudioStream {
	spec := sdl.AudioSpec{
		format:   .s16le
		channels: 1
		freq:     sample_rate
	}
	stream := sdl.open_audio_device_stream(sdl.audio_device_default_playback, &spec, nil, nil)
	if stream == nil {
		eprintln('Audio stream failed to open, running silent')
		return nil
	}
	sdl.resume_audio_stream_device(stream)
	return stream
}

fn (voices []Voice) pick() int {
	quietest := 0
	qamp := f32(1e9)
	for i := 0; i < voices.len; i++ {
		if !voices[i].is_active {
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
	voices[i].is_active = true
	voices[i].waveform = waveform
	voices[i].freq = freq
	voices[i].freq_slide_per_sec = slide
	voices[i].pulse_width = pw
	voices[i].phase = 0.0
	voices[i].amp = amp
	voices[i].decay = decay
	voices[i].sustain_left = life
}

fn mix_block(mix_buf &[]f32, voices &[]Voice, off int, cnt int) {
	end :: off + cnt
	for i := off; i < end; i++ {
		mix_buf[i] = 0.0
	}
	inv_sr :: f32(1.0) / f32(sample_rate)
	for v := 0; v < voices.len; v++ {
		if !voices[v].is_active {
			continue
		}
		phase := voices[v].phase
		freq := voices[v].freq
		slide_step := voices[v].freq_slide_per_sec * inv_sr
		amp := voices[v].amp
		decay_step :: voices[v].decay * inv_sr
		life := voices[v].sustain_left
		pw :: voices[v].pulse_width
		wf :: voices[v].waveform
		for i := off; i < end; i++ {
			phase = phase + freq * inv_sr
			if phase >= 1.0 {
				phase = phase - 1.0
			}
			s := f32(0.0)
			if wf == wave_pulse {
				s = if phase < pw { f32(1.0) } else { f32(-1.0) }
			} else if wf == wave_triangle {
				s = if phase < 0.5 { phase * 4.0 - 1.0 } else { 3.0 - phase * 4.0 }
			} else {
				s = frand() * 2.0 - 1.0
			}
			mix_buf[i] = mix_buf[i] + s * amp
			freq = clampf(freq + slide_step, 20.0, 9000.0)
			if life > 0.0 {
				amp = amp - amp * decay_step
				life = life - inv_sr
			} else {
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
		voices[v].sustain_left = life
		if amp < 0.001 {
			voices[v].is_active = false
		}
	}
}

bpm :: 132
eighth_samples :: 30 * sample_rate / bpm
eighth_sec :: f32(30.0) / f32(bpm)
song_steps :: 32
bass_roots :: [4]f32{82.41, 65.41, 73.42, 61.74}
lead_tones :: [16]f32{
	329.63, 392.0, 493.88, 659.25,
	261.63, 329.63, 392.0, 523.25,
	293.66, 369.99, 440.0, 587.33,
	246.94, 311.13, 369.99, 493.88,
}
arp_pattern :: [8]int{0, 1, 2, 3, 2, 1, 3, 2}

struct Song {
	step         int
	next_sample  int
	sample_pos   int
	unread_beats int
	has_lead     bool
}

fn trigger_step(voices []Voice, step int, lead bool) {
	bar :: (step / 8) % 4
	e :: step % 8
	root :: bass_roots[bar]
	f := if e % 2 == 1 { root * 2.0 } else { root }
	voices.play(wave_pulse, f, 0.0, 0.2, 6.0, eighth_sec * 0.7, 0.25)
	if e % 2 == 0 {
		voices.play(wave_triangle, 170.0, -1300.0, 0.75, 7.0, 0.11, 0.5) // kick
	} else {
		voices.play(wave_noise, 0.0, 0.0, 0.05, 60.0, 0.03, 0.5) // hi-hat
	}
	if e == 2 || e == 6 {
		voices.play(wave_noise, 0.0, 0.0, 0.24, 14.0, 0.09, 0.5) // snare
	}
	if lead {
		voices.play(wave_pulse, lead_tones[bar * 4 + arp_pattern[e]], 0.0, 0.1, 5.0, eighth_sec * 0.6, 0.5)
	}
}

fn audio_tick(stream &sdl.AudioStream, buf &void, mix_buf &[]f32, voices &[]Voice, song &Song, music bool) {
	if stream == nil {
		return
	}
	queued := sdl.get_audio_stream_queued(stream)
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
			if music {
				trigger_step(voices, song.step, song.has_lead)
			}
			if song.step % 2 == 0 {
				song.unread_beats++
			}
			song.step = (song.step + 1) % song_steps
			song.next_sample = song.next_sample + eighth_samples
		}
		chunk := n - off
		until_next :: song.next_sample - song.sample_pos
		if chunk > until_next {
			chunk = until_next
		}
		mix_block(mix_buf, voices, off, chunk)
		off = off + chunk
		song.sample_pos = song.sample_pos + chunk
	}
	for i := 0; i < n; i++ {
		m :: clampf(mix_buf[i] * 0.2, -1.0, 1.0)
		bits :: int(m * 32000.0) & 0xFFFF
		buf[i * 2] = bits & 0xFF
		buf[i * 2 + 1] = (bits >> 8) & 0xFF
	}
	sdl.put_audio_stream_data(stream, buf, n * 2)
}

fn sfx_shoot(v []Voice) {
	v.play(wave_pulse, 1400.0, -7000.0, 0.05, 20.0, 0.05, 0.25)
}

fn sfx_explode(v []Voice, big bool) {
	if big {
		v.play(wave_noise, 0.0, 0.0, 0.7, 2.5, 0.6, 0.5)
		v.play(wave_triangle, 90.0, -60.0, 0.8, 2.0, 0.6, 0.5)
	} else {
		v.play(wave_noise, 0.0, 0.0, 0.3, 9.0, 0.14, 0.5)
		v.play(wave_triangle, 140.0, -420.0, 0.35, 8.0, 0.16, 0.5)
	}
}

fn sfx_spawn(v []Voice) {
	v.play(wave_triangle, 260.0, 1400.0, 0.06, 6.0, 0.12, 0.5)
}

fn sfx_death(v []Voice) {
	v.play(wave_noise, 0.0, 0.0, 0.8, 1.6, 0.9, 0.5)
	v.play(wave_pulse, 520.0, -560.0, 0.3, 1.8, 0.9, 0.5)
	v.play(wave_triangle, 70.0, -40.0, 0.8, 1.5, 0.9, 0.5)
}

fn sfx_bomb(v []Voice) {
	v.play(wave_noise, 0.0, 0.0, 0.9, 1.2, 1.1, 0.5)
	v.play(wave_triangle, 55.0, -20.0, 1.0, 1.2, 1.1, 0.5)
	v.play(wave_pulse, 110.0, 900.0, 0.2, 2.5, 0.5, 0.5)
}

fn sfx_powerup(v []Voice) {
	v.play(wave_pulse, 660.0, 2600.0, 0.14, 4.0, 0.22, 0.5)
	v.play(wave_pulse, 990.0, 2600.0, 0.1, 4.0, 0.22, 0.25)
}

fn sfx_weapon_up(v []Voice) {
	v.play(wave_pulse, 330.0, 1200.0, 0.16, 2.5, 0.35, 0.5)
	v.play(wave_pulse, 495.0, 1800.0, 0.12, 2.5, 0.35, 0.25)
	v.play(wave_triangle, 165.0, 600.0, 0.4, 2.5, 0.35, 0.5)
	v.play(wave_noise, 0.0, 0.0, 0.15, 6.0, 0.2, 0.5)
}

fn sfx_hole_hit(v []Voice) {
	v.play(wave_triangle, 80.0, 300.0, 0.25, 10.0, 0.08, 0.5)
}

enum State {
	title
	play
	dead
	over
}

step_dt :: f32(1.0 / 120.0)

max_bullets :: 256
max_enemies :: 320
max_particles :: 4000
max_rings :: 48
max_holes :: 8

bullet_speed :: f32(980)
player_speed :: f32(370)
player_rad :: f32(9)

spawn_warm :: f32(1.0)

safe_spawn_dist :: f32(320)

safe_wake_dist :: f32(120)

hole_range :: f32(320)

weapon_levels :: 5
weapon_score :: [weapon_levels]int{0, 8000, 25000, 55000, 100000}

kind_seeker :: 0
kind_wanderer :: 1
kind_splitter :: 2
kind_mini :: 3
kind_hole :: 4

kind_r :: [5]int{60, 190, 80, 255, 255}
kind_g :: [5]int{170, 80, 255, 80, 70}
kind_b :: [5]int{255, 255, 120, 210, 40}
kind_rad :: [5]f32{14, 14, 15, 8, 22}
kind_pts :: [5]int{50, 25, 100, 50, 1000}
kind_hp :: [5]int{1, 1, 1, 1, 16}

struct Bullet {
	is_alive bool
	x        f32
	y        f32
	vx       f32
	vy       f32
}

struct Enemy {
	is_alive       bool
	kind           int
	x              f32
	y              f32
	vx             f32
	vy             f32
	angle          f32
	age            f32
	warmup_left    f32
	hp             int
	hit_flash_left f32
	eaten_count    int
}

struct Particle {
	x        f32
	y        f32
	vx       f32
	vy       f32
	life     f32
	max_life f32
	r        int
	g        int
	b        int
}

struct Ring {
	is_alive bool
	x        f32
	y        f32
	radius   f32
	speed    f32
	life     f32
	max_life f32
	r        int
	g        int
	b        int
}

struct Controls {
	move_x          f32
	move_y          f32
	mouse_x         f32
	mouse_y         f32
	is_arrow_aiming bool
	arrow_aim_x     f32
	arrow_aim_y     f32
	is_firing       bool
}

struct Game {
	state                 State
	is_paused             bool
	clock                 f32
	game_time             f32
	ship_x                f32
	ship_y                f32
	ship_vx               f32
	ship_vy               f32
	ship_angle            f32
	fire_cooldown         f32
	invulnerable_left     f32
	lives                 int
	bombs                 int
	score                 int
	high_score            int
	multiplier            int
	kills_since_death     int
	next_extra_life_score int
	weapon                int
	spawn_cooldown        f32
	swarm_cooldown        f32
	shake                 f32
	flash                 f32
	respawn_left          f32
	firework_cooldown     f32
	banner                string
	banner_left           f32
	has_new_high_score    bool
	oldest_particle       int
	hole_count            int
	hole_x                [max_holes]f32
	hole_y                [max_holes]f32
	hole_rad              [max_holes]f32
	hole_enemy            [max_holes]int
	bullets               []Bullet
	enemies               []Enemy
	particles             []Particle
	rings                 []Ring
	grid                  []GridPt
	voices                []Voice
}

fn (gm &Game) say(s string) {
	gm.banner = s
	gm.banner_left = 2.2
}

fn (gm &Game) particle(x f32, y f32, vx f32, vy f32, life f32, r int, g int, b int) {
	p := &gm.particles[gm.oldest_particle]
	gm.oldest_particle = (gm.oldest_particle + 1) % max_particles
	p.x = x
	p.y = y
	p.vx = vx
	p.vy = vy
	p.life = life
	p.max_life = life
	p.r = r
	p.g = g
	p.b = b
}

fn (gm &Game) explode(x f32, y f32, r int, g int, b int, count int, speed f32) {
	for k := 0; k < count; k++ {
		ang := frand() * two_pi
		sp := speed * (0.08 + frand() * frand() * 0.92 + frand() * 0.1)
		hot :: frand() < 0.25
		pr := if hot { (r + 255) / 2 } else { r }
		pg := if hot { (g + 255) / 2 } else { g }
		pb := if hot { (b + 255) / 2 } else { b }
		gm.particle(x, y, tcos(ang) * sp, tsin(ang) * sp, frange(0.45, 1.3), pr, pg, pb)
	}
}

fn (gm &Game) ring(x f32, y f32, speed f32, life f32, r int, g int, b int) {
	for i := 0; i < gm.rings.len; i++ {
		if !gm.rings[i].is_alive {
			gm.rings[i] = Ring{
				is_alive: true
				x:        x
				y:        y
				speed:    speed
				life:     life
				max_life: life
				r:        r
				g:        g
				b:        b
			}
			return
		}
	}
}

fn (gm &Game) gravity(x f32, y f32, strength f32) Vec2 {
	res := Vec2{}
	for k := 0; k < gm.hole_count; k++ {
		dx :: gm.hole_x[k] - x
		dy :: gm.hole_y[k] - y
		d2 := dx * dx + dy * dy
		if d2 < hole_range * hole_range && d2 > 1.0 {
			d :: math.sqrtf(d2)
			f :: strength * (1.0 - d / hole_range)
			res.x += dx / d * f
			res.y += dy / d * f
		}
	}
	return res
}

fn (gm &Game) swallowing_hole(x f32, y f32, scale f32) int {
	for k := 0; k < gm.hole_count; k++ {
		dx :: gm.hole_x[k] - x
		dy :: gm.hole_y[k] - y
		rad :: gm.hole_rad[k] * scale
		if dx * dx + dy * dy < rad * rad {
			return gm.hole_enemy[k]
		}
	}
	return -1
}

fn hole_radius(e &Enemy) f32 {
	return kind_rad[kind_hole] * (1.0 + f32(e.eaten_count) * 0.06)
}

fn (gm &Game) collect_holes() {
	gm.hole_count = 0
	for i := 0; i < gm.enemies.len; i++ {
		e := &gm.enemies[i]
		if e.is_alive && e.kind == kind_hole && e.warmup_left <= 0.0 && gm.hole_count < max_holes {
			gm.hole_x[gm.hole_count] = e.x
			gm.hole_y[gm.hole_count] = e.y
			gm.hole_rad[gm.hole_count] = hole_radius(e)
			gm.hole_enemy[gm.hole_count] = i
			gm.hole_count++
		}
	}
}

fn (gm &Game) count_holes() int {
	n := 0
	for i := 0; i < gm.enemies.len; i++ {
		if gm.enemies[i].is_alive && gm.enemies[i].kind == kind_hole {
			n++
		}
	}
	return n
}

fn (gm &Game) spawn_enemy(kind int, x f32, y f32, warm f32) int {
	for i := 0; i < gm.enemies.len; i++ {
		if !gm.enemies[i].is_alive {
			gm.enemies[i] = Enemy{
				is_alive:    true
				kind:        kind
				x:           clampf(x, arena_x0 + 20.0, arena_x1 - 20.0)
				y:           clampf(y, arena_y0 + 20.0, arena_y1 - 20.0)
				angle:       frand() * two_pi
				warmup_left: warm
				hp:          kind_hp[kind]
			}
			return i
		}
	}
	return -1
}

fn (gm &Game) spawn_random(kind int) {
	for tries := 0; tries < 24; tries++ {
		x := frange(arena_x0 + 40.0, arena_x1 - 40.0)
		y := frange(arena_y0 + 40.0, arena_y1 - 40.0)
		dx :: x - gm.ship_x
		dy :: y - gm.ship_y
		if dx * dx + dy * dy > safe_spawn_dist * safe_spawn_dist {
			if gm.spawn_enemy(kind, x, y, spawn_warm) >= 0 {
				sfx_spawn(gm.voices)
			}
			return
		}
	}
}

fn (gm &Game) add_kill(pts int) {
	gm.score += pts * gm.multiplier
	gm.kills_since_death++
	m :: clampi(1 + gm.kills_since_death / 25, 1, 10)
	if m > gm.multiplier {
		gm.multiplier = m
		gm.say('MULTIPLIER UP!')
		sfx_powerup(gm.voices)
	}
	if gm.score >= gm.next_extra_life_score {
		gm.next_extra_life_score += 40000
		gm.lives++
		gm.bombs++
		gm.say('EXTRA LIFE + BOMB')
		sfx_powerup(gm.voices)
	}
	for gm.weapon < weapon_levels - 1 && gm.score >= weapon_score[gm.weapon + 1] {
		gm.weapon++
		gm.say('WEAPON UP!')
		sfx_weapon_up(gm.voices)
		gm.ring(gm.ship_x, gm.ship_y, 650.0, 0.55, 255, 210, 110)
		gm.ring(gm.ship_x, gm.ship_y, 380.0, 0.7, 255, 255, 255)
		grid_push(gm.grid, gm.ship_x, gm.ship_y, 700.0, 300.0)
	}
}

fn (gm &Game) kill_enemy(i int, award bool, split bool) {
	e := &gm.enemies[i]
	e.is_alive = false
	k := e.kind
	r := kind_r[k]
	g := kind_g[k]
	b := kind_b[k]
	if k == kind_hole {
		gm.explode(e.x, e.y, r, g, b, 260, 820)
		gm.explode(e.x, e.y, 255, 200, 120, 140, 420)
		gm.ring(e.x, e.y, 900.0, 0.6, r, g, b)
		gm.ring(e.x, e.y, 500.0, 0.8, 255, 200, 120)
		grid_push(gm.grid, e.x, e.y, 1500.0, 340.0)
		gm.shake += 0.6
		sfx_explode(gm.voices, true)
	} else {
		gm.explode(e.x, e.y, r, g, b, 44, 560)
		gm.ring(e.x, e.y, 420.0, 0.3, r, g, b)
		grid_push(gm.grid, e.x, e.y, 420.0, 120.0)
		gm.shake += 0.06
		sfx_explode(gm.voices, false)
	}
	if award {
		gm.add_kill(kind_pts[k])
	}
	if split && k == kind_splitter {
		for n := 0; n < 3; n++ {
			j :: gm.spawn_enemy(kind_mini, e.x, e.y, 0.0)
			if j >= 0 {
				a := e.angle + f32(n) * two_pi / 3.0
				gm.enemies[j].vx = tcos(a) * 320.0
				gm.enemies[j].vy = tsin(a) * 320.0
			}
		}
	}
}

fn (gm &Game) vortex_burst(i int) {
	e :: &gm.enemies[i]
	x := e.x
	y := e.y
	gm.kill_enemy(i, false, false)
	gm.say('THE VORTEX BURST!')
	for n := 0; n < 8; n++ {
		j :: gm.spawn_enemy(kind_mini, x, y, 0.0)
		if j >= 0 {
			a := f32(n) * two_pi / 8.0
			gm.enemies[j].vx = tcos(a) * 420.0
			gm.enemies[j].vy = tsin(a) * 420.0
		}
	}
}

fn (gm &Game) clear_field() {
	for i := 0; i < gm.enemies.len; i++ {
		if gm.enemies[i].is_alive {
			gm.kill_enemy(i, false, false)
		}
	}
	for i := 0; i < gm.bullets.len; i++ {
		gm.bullets[i].is_alive = false
	}
}

fn (gm &Game) start() {
	gm.clear_field()
	gm.state = .play
	gm.is_paused = false
	gm.game_time = 0.0
	gm.ship_x = f32(win_w) * 0.5
	gm.ship_y = f32(win_h) * 0.5
	gm.ship_vx = 0.0
	gm.ship_vy = 0.0
	gm.ship_angle = -half_pi
	gm.invulnerable_left = 2.0
	gm.lives = 3
	gm.bombs = 3
	gm.score = 0
	gm.multiplier = 1
	gm.kills_since_death = 0
	gm.weapon = 0
	gm.next_extra_life_score = 40000
	gm.spawn_cooldown = 1.0
	gm.swarm_cooldown = 30.0
	gm.has_new_high_score = false
	gm.ring(gm.ship_x, gm.ship_y, 700.0, 0.6, 255, 240, 200)
	grid_push(gm.grid, gm.ship_x, gm.ship_y, 900.0, 420.0)
	gm.say('SURVIVE')
	sfx_powerup(gm.voices)
}

fn (gm &Game) player_die() {
	gm.explode(gm.ship_x, gm.ship_y, 255, 240, 180, 380, 760)
	gm.explode(gm.ship_x, gm.ship_y, 255, 120, 40, 220, 420)
	gm.ring(gm.ship_x, gm.ship_y, 1000.0, 0.7, 255, 240, 200)
	gm.ring(gm.ship_x, gm.ship_y, 600.0, 0.9, 255, 120, 40)
	grid_push(gm.grid, gm.ship_x, gm.ship_y, 1900.0, 560.0)
	gm.clear_field()
	gm.shake = 1.3
	gm.flash = 0.5
	sfx_death(gm.voices)
	gm.lives--
	gm.multiplier = 1
	gm.kills_since_death = 0
	gm.state = .dead
	gm.respawn_left = 2.4
}

fn (gm &Game) respawn() {
	gm.state = .play
	gm.ship_x = f32(win_w) * 0.5
	gm.ship_y = f32(win_h) * 0.5
	gm.ship_vx = 0.0
	gm.ship_vy = 0.0
	gm.invulnerable_left = 2.5
	gm.spawn_cooldown = 1.5
	gm.ring(gm.ship_x, gm.ship_y, 700.0, 0.6, 255, 240, 200)
	grid_push(gm.grid, gm.ship_x, gm.ship_y, 900.0, 420.0)
}

fn (gm &Game) bomb() {
	if gm.state != .play || gm.bombs <= 0 || gm.is_paused {
		return
	}
	gm.bombs--
	for i := 0; i < gm.enemies.len; i++ {
		if gm.enemies[i].is_alive {
			gm.kill_enemy(i, true, false)
		}
	}
	gm.ring(gm.ship_x, gm.ship_y, 1500.0, 0.8, 255, 255, 255)
	gm.ring(gm.ship_x, gm.ship_y, 1100.0, 0.9, 120, 200, 255)
	grid_push(gm.grid, gm.ship_x, gm.ship_y, 2400.0, 900.0)
	gm.flash = 0.7
	gm.shake = 0.9
	sfx_bomb(gm.voices)
}

fn (gm &Game) fire_bullet(x f32, y f32, ang f32) {
	for i := 0; i < gm.bullets.len; i++ {
		b := &gm.bullets[i]
		if !b.is_alive {
			b.is_alive = true
			b.x = x
			b.y = y
			b.vx = tcos(ang) * bullet_speed
			b.vy = tsin(ang) * bullet_speed
			return
		}
	}
}

fn (gm &Game) fire(ang f32) {
	ox := tcos(ang) * 12.0
	oy := tsin(ang) * 12.0
	if gm.weapon >= 3 {
		for n := -3; n <= 3; n++ {
			gm.fire_bullet(gm.ship_x + ox, gm.ship_y + oy, ang + f32(n) * 0.085)
		}
		if gm.weapon >= 4 {
			gm.fire_bullet(gm.ship_x - ox, gm.ship_y - oy, ang + pi - 0.25)
			gm.fire_bullet(gm.ship_x - ox, gm.ship_y - oy, ang + pi + 0.25)
		}
	} else if gm.weapon == 2 {
		for n := -2; n <= 2; n++ {
			gm.fire_bullet(gm.ship_x + ox, gm.ship_y + oy, ang + f32(n) * 0.09)
		}
	} else if gm.weapon == 1 {
		for n := -1; n <= 1; n++ {
			gm.fire_bullet(gm.ship_x + ox, gm.ship_y + oy, ang + f32(n) * 0.08)
		}
	} else {
		sx := -tsin(ang) * 5.0
		sy := tcos(ang) * 5.0
		gm.fire_bullet(gm.ship_x + ox + sx, gm.ship_y + oy + sy, ang)
		gm.fire_bullet(gm.ship_x + ox - sx, gm.ship_y + oy - sy, ang)
	}
	sfx_shoot(gm.voices)
}

fn (gm &Game) update_player(ctl &Controls, dt f32) {
	pull :: gm.gravity(gm.ship_x, gm.ship_y, 2600.0)
	k :: clampf(dt * 14.0, 0.0, 1.0)
	gm.ship_vx += (ctl.move_x * player_speed - gm.ship_vx) * k + pull.x * dt
	gm.ship_vy += (ctl.move_y * player_speed - gm.ship_vy) * k + pull.y * dt
	gm.ship_x = clampf(gm.ship_x + gm.ship_vx * dt, arena_x0 + 14.0, arena_x1 - 14.0)
	gm.ship_y = clampf(gm.ship_y + gm.ship_vy * dt, arena_y0 + 14.0, arena_y1 - 14.0)
	if gm.ship_vx * gm.ship_vx + gm.ship_vy * gm.ship_vy > 900.0 {
		gm.ship_angle = math.atan2f(gm.ship_vy, gm.ship_vx)
		if frand() < 0.7 {
			back := gm.ship_angle + pi + frange(-0.35, 0.35)
			sp := frange(120.0, 300.0)
			gm.particle(gm.ship_x - tcos(gm.ship_angle) * 8.0, gm.ship_y - tsin(gm.ship_angle) * 8.0, tcos(back) * sp, tsin(back) * sp, frange(0.15, 0.4), 255, 150, 40)
		}
	}
	if gm.swallowing_hole(gm.ship_x, gm.ship_y, 0.8) >= 0 && gm.invulnerable_left <= 0.0 {
		gm.player_die()
		return
	}
	gm.invulnerable_left -= dt
	gm.fire_cooldown -= dt
	if ctl.is_firing && gm.fire_cooldown <= 0.0 {
		gm.fire_cooldown = 0.085
		if ctl.is_arrow_aiming {
			gm.fire(math.atan2f(ctl.arrow_aim_y, ctl.arrow_aim_x))
		} else {
			gm.fire(math.atan2f(ctl.mouse_y - gm.ship_y, ctl.mouse_x - gm.ship_x))
		}
	}
}

fn (gm &Game) pick_kind() int {
	r := frand()
	if gm.game_time > 60.0 && r < 0.04 && gm.count_holes() < 3 {
		return kind_hole
	}
	if gm.game_time > 30.0 && r < 0.28 {
		return kind_splitter
	}
	return if r < 0.68 { kind_seeker } else { kind_wanderer }
}

fn (gm &Game) update_spawning(dt f32) {
	gm.spawn_cooldown -= dt
	if gm.spawn_cooldown <= 0.0 {
		gm.spawn_cooldown = clampf(1.8 - gm.game_time * 0.008, 0.45, 1.8)
		n :: clampi(1 + int(gm.game_time / 40.0), 1, 4)
		for k := 0; k < n; k++ {
			gm.spawn_random(gm.pick_kind())
		}
	}
	gm.swarm_cooldown -= dt
	if gm.swarm_cooldown <= 0.0 {
		gm.swarm_cooldown = 28.0
		per :: clampi(2 + int(gm.game_time / 45.0), 2, 7)
		for c := 0; c < 4; c++ {
			// Avoid spawning directly on player
			cx :: if c % 2 == 0 { arena_x0 + 40.0 } else { arena_x1 - 40.0 }
			cy :: if c < 2 { arena_y0 + 40.0 } else { arena_y1 - 40.0 }
			dx :: cx - gm.ship_x
			dy :: cy - gm.ship_y
			if dx * dx + dy * dy < safe_spawn_dist * safe_spawn_dist {
				continue
			}
			for k := 0; k < per; k++ {
				gm.spawn_enemy(kind_seeker, cx + frange(-30.0, 30.0), cy + frange(-30.0, 30.0), spawn_warm)
			}
		}
		gm.say('SWARM INCOMING')
		sfx_spawn(gm.voices)
	}
}

fn (gm &Game) update_bullets(dt f32) {
	for i := 0; i < gm.bullets.len; i++ {
		b := &gm.bullets[i]
		if !b.is_alive {
			continue
		}
		pull :: gm.gravity(b.x, b.y, 5200.0)
		b.vx += pull.x * dt
		b.vy += pull.y * dt
		b.x += b.vx * dt
		b.y += b.vy * dt
		grid_push(gm.grid, b.x, b.y, 22.0, 36.0)
		if b.x < arena_x0 || b.x > arena_x1 || b.y < arena_y0 || b.y > arena_y1 {
			b.is_alive = false
			x := clampf(b.x, arena_x0, arena_x1)
			y := clampf(b.y, arena_y0, arena_y1)
			for n := 0; n < 5; n++ {
				a := frand() * two_pi
				gm.particle(x, y, tcos(a) * 200.0, tsin(a) * 200.0, 0.3, 255, 190, 90)
			}
			continue
		}
		for j := 0; j < gm.enemies.len; j++ {
			e := &gm.enemies[j]
			if !e.is_alive || e.warmup_left > 0.0 {
				continue
			}
			rad :: if e.kind == kind_hole { hole_radius(e) } else { kind_rad[e.kind] }
			dx :: e.x - b.x
			dy :: e.y - b.y
			if dx * dx + dy * dy < (rad + 4.0) * (rad + 4.0) {
				b.is_alive = false
				e.hp--
				if e.hp <= 0 {
					gm.kill_enemy(j, true, true)
				} else {
					e.hit_flash_left = 0.06
					gm.explode(b.x, b.y, kind_r[e.kind], kind_g[e.kind], kind_b[e.kind], 6, 300)
					grid_push(gm.grid, e.x, e.y, 120.0, 90.0)
					sfx_hole_hit(gm.voices)
				}
				break
			}
		}
	}
}

fn (e &Enemy) limit(max_speed f32) {
	s2 := e.vx * e.vx + e.vy * e.vy
	if s2 > max_speed * max_speed {
		s :: math.sqrtf(s2)
		e.vx = e.vx / s * max_speed
		e.vy = e.vy / s * max_speed
	}
}

fn (e &Enemy) chase(tx f32, ty f32, accel f32, dt f32) {
	dx :: tx - e.x
	dy := ty - e.y
	d :: math.sqrtf(dx * dx + dy * dy) + 0.01
	e.vx += dx / d * accel * dt
	e.vy += dy / d * accel * dt
}

fn (gm &Game) update_enemies(dt f32) {
	playing := gm.state == .play
	for i := 0; i < gm.enemies.len; i++ {
		e := &gm.enemies[i]
		if !e.is_alive {
			continue
		}
		e.age += dt
		e.hit_flash_left -= dt
		if e.warmup_left > 0.0 {
			e.warmup_left -= dt
			if e.warmup_left <= 0.0 && playing && e.kind != kind_mini {
				dx := e.x - gm.ship_x
				dy := e.y - gm.ship_y
				if dx * dx + dy * dy < safe_wake_dist * safe_wake_dist {
					e.warmup_left = 0.05
				}
			}
			continue
		}
		k :: e.kind
		if k == kind_hole {
			grid_push(gm.grid, e.x, e.y, -48.0, 210.0)
			if frand() < 0.5 {
				a := frand() * two_pi
				rr := frange(90.0, 170.0)
				gm.particle(e.x + tcos(a) * rr, e.y + tsin(a) * rr, -tsin(a) * 180.0, tcos(a) * 180.0, 1.2, 255, 90 + int(frand() * 120.0), 40)
			}
			continue
		}
		if k == kind_wanderer || !playing {
			e.angle += frange(-1.0, 1.0) * 7.0 * dt
			e.vx += (tcos(e.angle) * 130.0 - e.vx) * clampf(dt * 3.0, 0.0, 1.0)
			e.vy += (tsin(e.angle) * 130.0 - e.vy) * clampf(dt * 3.0, 0.0, 1.0)
		} else if k == kind_seeker {
			e.chase(gm.ship_x, gm.ship_y, 600.0, dt)
			e.limit(210.0)
		} else if k == kind_splitter {
			e.chase(gm.ship_x, gm.ship_y, 520.0, dt)
			e.limit(150.0)
			e.angle += dt * 1.5
		} else if k == kind_mini {
			e.chase(gm.ship_x + tcos(e.age * 5.0) * 60.0, gm.ship_y + tsin(e.age * 5.0) * 60.0, 1100.0, dt)
			e.limit(270.0)
		}
		pull :: gm.gravity(e.x, e.y, 900.0)
		e.vx += pull.x * dt
		e.vy += pull.y * dt
		e.x += e.vx * dt
		e.y += e.vy * dt
		rad :: kind_rad[k]
		if e.x < arena_x0 + rad {
			e.x = arena_x0 + rad
			e.vx = absf(e.vx)
			e.angle = pi - e.angle
		}
		if e.x > arena_x1 - rad {
			e.x = arena_x1 - rad
			e.vx = -absf(e.vx)
			e.angle = pi - e.angle
		}
		if e.y < arena_y0 + rad {
			e.y = arena_y0 + rad
			e.vy = absf(e.vy)
			e.angle = -e.angle
		}
		if e.y > arena_y1 - rad {
			e.y = arena_y1 - rad
			e.vy = -absf(e.vy)
			e.angle = -e.angle
		}
		h := gm.swallowing_hole(e.x, e.y, 1.0)
		if h >= 0 {
			e.is_alive = false
			gm.explode(e.x, e.y, kind_r[k], kind_g[k], kind_b[k], 16, 200)
			hole := &gm.enemies[h]
			hole.eaten_count++
			hole.hp += 2
			hole.hit_flash_left = 0.1
			grid_push(gm.grid, hole.x, hole.y, -400.0, 160.0)
			if hole.eaten_count >= 10 {
				gm.vortex_burst(h)
			}
			continue
		}
		if playing && gm.invulnerable_left <= 0.0 {
			dx := e.x - gm.ship_x
			dy := e.y - gm.ship_y
			rr := rad + player_rad
			if dx * dx + dy * dy < rr * rr {
				gm.player_die()
				return
			}
		}
	}
	for i := 0; i < gm.enemies.len; i++ {
		a := &gm.enemies[i]
		if !a.is_alive || a.warmup_left > 0.0 || a.kind == kind_hole {
			continue
		}
		for j := i + 1; j < gm.enemies.len; j++ {
			b := &gm.enemies[j]
			if !b.is_alive || b.warmup_left > 0.0 || b.kind == kind_hole {
				continue
			}
			dx :: b.x - a.x
			dy :: b.y - a.y
			rr :: kind_rad[a.kind] + kind_rad[b.kind]
			d2 := dx * dx + dy * dy
			if d2 < rr * rr && d2 > 0.01 {
				d := math.sqrtf(d2)
				push :: (rr - d) * 0.5 / d
				a.x -= dx * push
				a.y -= dy * push
				b.x += dx * push
				b.y += dy * push
			}
		}
	}
}

fn (gm &Game) update_particles(dt f32) {
	damp :: 1.0 - 2.4 * dt
	for i := 0; i < gm.particles.len; i++ {
		p := &gm.particles[i]
		if p.life <= 0.0 {
			continue
		}
		p.life -= dt
		if gm.hole_count > 0 {
			pull :: gm.gravity(p.x, p.y, 4200.0)
			p.vx += pull.x * dt
			p.vy += pull.y * dt
			if gm.swallowing_hole(p.x, p.y, 0.5) >= 0 {
				p.life = 0.0
				continue
			}
		}
		p.vx *= damp
		p.vy *= damp
		p.x += p.vx * dt
		p.y += p.vy * dt
		if p.x < arena_x0 || p.x > arena_x1 {
			p.vx = -p.vx * 0.6
			p.x = clampf(p.x, arena_x0, arena_x1)
		}
		if p.y < arena_y0 || p.y > arena_y1 {
			p.vy = -p.vy * 0.6
			p.y = clampf(p.y, arena_y0, arena_y1)
		}
	}
}

fn (gm &Game) update_demo(dt f32) {
	gm.firework_cooldown -= dt
	if gm.firework_cooldown > 0.0 {
		return
	}
	gm.firework_cooldown = frange(0.5, 1.2)
	x := frange(120.0, f32(win_w) - 120.0)
	y := frange(120.0, f32(win_h) - 120.0)
	k :: int(frand() * 4.0)
	gm.explode(x, y, kind_r[k], kind_g[k], kind_b[k], 70, 600)
	gm.ring(x, y, 500.0, 0.4, kind_r[k], kind_g[k], kind_b[k])
	grid_push(gm.grid, x, y, 700.0, 180.0)
	alive := 0
	for i := 0; i < gm.enemies.len; i++ {
		if gm.enemies[i].is_alive {
			alive++
		}
	}
	if alive < 10 {
		gm.spawn_enemy(kind_wanderer, x, y, spawn_warm)
	}
}

fn (gm &Game) update(ctl &Controls, dt f32) {
	gm.clock += dt
	grid_step(&gm.grid, dt)
	gm.collect_holes()
	match gm.state {
		.play {
			gm.game_time += dt
			gm.update_player(ctl, dt)
			if gm.state == .play {
				gm.update_spawning(dt)
			}
		}
		.dead {
			gm.respawn_left -= dt
			if gm.respawn_left <= 0.0 {
				if gm.lives >= 0 {
					gm.respawn()
				} else {
					gm.state = .over
					if gm.score > gm.high_score {
						gm.high_score = gm.score
						gm.has_new_high_score = true
					}
				}
			}
		}
		.title, .over {
			gm.update_demo(dt)
		}
	}
	gm.update_bullets(dt)
	gm.update_enemies(dt)
	gm.update_particles(dt)
	for i := 0; i < gm.rings.len; i++ {
		rg := &gm.rings[i]
		if rg.is_alive {
			rg.radius += rg.speed * dt
			rg.life -= dt
			rg.is_alive = rg.life > 0.0
		}
	}
	gm.shake = clampf(gm.shake - dt * 2.2, 0.0, 1.5)
	gm.flash = clampf(gm.flash - dt * 1.6, 0.0, 1.0)
	gm.banner_left -= dt
}

fn draw_enemy(gx &Gfx, e &Enemy) {
	k :: e.kind
	r := kind_r[k]
	g := kind_g[k]
	b := kind_b[k]
	sc := f32(1)
	if e.warmup_left > 0.0 {
		w := e.warmup_left / spawn_warm
		sc = 1.0 + w * 1.6
		fade := (1.0 - w) * (0.55 + 0.45 * tsin(e.age * 32.0))
		r = int(f32(r) * fade)
		g = int(f32(g) * fade)
		b = int(f32(b) * fade)
	}
	if e.hit_flash_left > 0.0 {
		r = 255
		g = 255
		b = 255
	}
	if k == kind_seeker {
		w := tsin(e.age * 9.0) * 0.18
		gx.outline(outline_diamond, e.x, e.y, 0.0, sc * (1.0 + w), sc * (1.0 - w), r, g, b)
	} else if k == kind_wanderer {
		gx.outline(outline_wheel, e.x, e.y, e.age * 5.0, sc, sc, r, g, b)
	} else if k == kind_splitter {
		gx.outline(outline_square, e.x, e.y, e.angle, sc, sc, r, g, b)
		gx.outline(outline_inner, e.x, e.y, -e.age * 2.5, sc, sc, r / 2 + 60, g / 2 + 60, b / 2 + 60)
	} else if k == kind_mini {
		gx.outline(outline_square, e.x, e.y, e.age * 7.0, sc * 0.55, sc * 0.55, r, g, b)
	} else {
		rad := hole_radius(e) * sc * (1.0 + 0.12 * tsin(e.age * 7.0))
		gx.circle(e.x, e.y, rad, 28, r, g, b)
		gx.circle(e.x, e.y, rad * 0.55, 18, r / 2, g / 2, b / 3)
		// spiral arms around the hole
		for arm := 0; arm < 4; arm++ {
			base := -e.age * 2.6 + f32(arm) * half_pi
			px := e.x + tcos(base) * rad
			py := e.y + tsin(base) * rad
			for s := 1; s <= 5; s++ {
				rr :: rad * (1.0 + f32(s) * 0.22)
				a := base + f32(s) * 0.32
				nx := e.x + tcos(a) * rr
				ny := e.y + tsin(a) * rr
				f := 1.0 - f32(s) / 6.0
				gx.glow(px, py, nx, ny, int(f32(r) * f), int(f32(g) * f), int(f32(b) * f))
				px = nx
				py = ny
			}
		}
	}
}

fn draw_world(gx &Gfx, gm &Game, ctl &Controls) {
	tint := 0.5 + 0.5 * tsin(gm.clock * 0.4)
	grid_draw(gx, gm.grid, tint)

	br := int(120.0 + 100.0 * tsin(gm.clock * 0.7))
	bg := int(80.0 + 60.0 * tsin(gm.clock * 0.9 + 2.0))
	bb := 255
	gx.glow(arena_x0, arena_y0, arena_x1, arena_y0, br, bg, bb)
	gx.glow(arena_x1, arena_y0, arena_x1, arena_y1, br, bg, bb)
	gx.glow(arena_x1, arena_y1, arena_x0, arena_y1, br, bg, bb)
	gx.glow(arena_x0, arena_y1, arena_x0, arena_y0, br, bg, bb)

	for i := 0; i < gm.particles.len; i++ {
		p :: &gm.particles[i]
		if p.life <= 0.0 {
			continue
		}
		f := p.life / p.max_life
		gx.color(int(f32(p.r) * f), int(f32(p.g) * f), int(f32(p.b) * f))
		tx := p.vx * 0.028
		ty := p.vy * 0.028
		if absf(tx) + absf(ty) < 1.5 {
			tx = 1.5
		}
		gx.line(p.x, p.y, p.x - tx, p.y - ty)
	}

	for i := 0; i < gm.rings.len; i++ {
		rg :: &gm.rings[i]
		if rg.is_alive {
			f := rg.life / rg.max_life
			gx.circle(rg.x, rg.y, rg.radius, 48, int(f32(rg.r) * f), int(f32(rg.g) * f), int(f32(rg.b) * f))
		}
	}

	for i := 0; i < gm.bullets.len; i++ {
		b :: &gm.bullets[i]
		if b.is_alive {
			gx.glow(b.x, b.y, b.x - b.vx * 0.014, b.y - b.vy * 0.014, 255, 210, 110)
		}
	}

	for i := 0; i < gm.enemies.len; i++ {
		if gm.enemies[i].is_alive {
			draw_enemy(gx, &gm.enemies[i])
		}
	}

	if gm.state == .play {
		// the ship blinks while it can not be hurt
		if gm.invulnerable_left <= 0.0 || int(gm.clock * 14.0) % 2 == 0 {
			gx.outline(outline_ship, gm.ship_x, gm.ship_y, gm.ship_angle, 1.0, 1.0, 255, 245, 215)
			gx.outline(outline_ship, gm.ship_x, gm.ship_y, gm.ship_angle, 0.45, 0.45, 255, 150, 60)
		}
		if !ctl.is_arrow_aiming {
			draw_crosshair(gx, ctl.mouse_x, ctl.mouse_y)
		}
	}
}

fn draw_title(gx &Gfx, gm &Game) {
	cx := f32(win_w) * 0.5
	hue := gm.clock * 1.3
	r := int(170.0 + 85.0 * tsin(hue))
	g := int(90.0 + 80.0 * tsin(hue + 2.1))
	b := int(200.0 + 55.0 * tsin(hue + 4.2))
	wob := tsin(gm.clock * 2.0) * 6.0
	gx.text_center(cx + 4.0, 168.0 + wob + 4.0, 'NEON WARP', 8.0, r / 3, g / 3, b / 3)
	gx.text_center(cx, 168.0 + wob, 'NEON WARP', 8.0, r, g, b)
	gx.text_center(cx, 262.0, 'A TWIN-STICK ARENA SHOOTER WRITTEN IN W', 2.0, 150, 170, 255)
	if int(gm.clock * 2.0) % 2 == 0 {
		gx.text_center(cx, 390.0, 'PRESS ENTER OR CLICK TO PLAY', 2.5, 255, 230, 120)
	}
	gx.text_center(cx, 470.0, 'WASD  MOVE        MOUSE  AIM        LMB  FIRE', 1.5, 190, 200, 230)
	gx.text_center(cx, 494.0, 'ARROWS  AIM AND FIRE       RMB / SPACE  BOMB       P  PAUSE', 1.5, 190, 200, 230)
	gx.text_center(cx, 548.0, 'SEEKER 50   WANDERER 25   SPLITTER 100   BLACK HOLE 1000', 1.5, 120, 130, 180)
	if gm.high_score > 0 {
		gx.text_center(cx - 60.0, 600.0, 'HIGH SCORE', 2.0, 255, 120, 200)
		gx.text(cx + 30.0, 600.0, '${gm.high_score}'@temp, 2.0, 255, 255, 255)
	}
	gx.text_center(cx, 720.0, 'SINE TABLE MADE BY THE W COMPILER AT COMPILE TIME', 1.0, 80, 90, 140)
}

fn draw_hud(gx &Gfx, gm &Game) {
	if gm.state == .title {
		draw_title(gx, gm)
		return
	}
	cx := f32(win_w) * 0.5
	gx.text(24.0, 20.0, 'SCORE', 1.5, 120, 140, 255)
	gx.text(24.0, 36.0, '${gm.score}'@temp, 3.0, 255, 255, 255)
	gx.text(24.0, 66.0, 'x', 2.0, 255, 210, 80)
	gx.text(40.0, 66.0, '${gm.multiplier}'@temp, 2.0, 255, 210, 80)

	gx.text_right(f32(win_w) - 24.0, 20.0, 'HIGH', 1.5, 255, 120, 200)
	hi :: if gm.score > gm.high_score { gm.score } else { gm.high_score }
	gx.text_right(f32(win_w) - 24.0, 36.0, '${hi}'@temp, 2.0, 255, 255, 255)

	for k := 0; k < gm.lives; k++ {
		gx.outline(outline_ship, cx - 30.0 - f32(k) * 26.0, 32.0, -half_pi, 0.75, 0.75, 255, 245, 215)
	}
	for k := 0; k < gm.bombs; k++ {
		gx.circle(cx + 30.0 + f32(k) * 22.0, 32.0, 7.0, 12, 120, 200, 255)
	}

	if gm.banner_left > 0.0 && gm.state != .over {
		f := clampf(gm.banner_left, 0.0, 1.0)
		gx.text_center(cx, 150.0, gm.banner, 3.0, int(255.0 * f), int(230.0 * f), int(140.0 * f))
	}

	if gm.is_paused {
		gx.text_center(cx, 330.0, 'PAUSED', 5.0, 255, 255, 255)
		gx.text_center(cx, 390.0, 'PRESS P TO CONTINUE', 2.0, 180, 190, 230)
	}

	if gm.state == .over {
		gx.text_center(cx, 250.0, 'GAME OVER', 7.0, 255, 80, 120)
		gx.text_center(cx, 340.0, 'FINAL SCORE', 2.0, 150, 170, 255)
		gx.text_center(cx, 366.0, '${gm.score}'@temp, 4.0, 255, 255, 255)
		if gm.has_new_high_score && int(gm.clock * 3.0) % 2 == 0 {
			gx.text_center(cx, 420.0, 'NEW HIGH SCORE!', 3.0, 255, 210, 80)
		}
		gx.text_center(cx, 500.0, 'PRESS ENTER OR CLICK TO PLAY AGAIN', 2.0, 255, 230, 120)
	}
}

fn bot_controls(gm &Game, ctl &Controls) {
	ctl.move_x = tcos(gm.clock * 0.6)
	ctl.move_y = tsin(gm.clock * 0.9)
	best := f32(1e9)
	for i := 0; i < gm.enemies.len; i++ {
		e :: &gm.enemies[i]
		if !e.is_alive || e.warmup_left > 0.0 {
			continue
		}
		dx :: e.x - gm.ship_x
		dy :: e.y - gm.ship_y
		d2 :: dx * dx + dy * dy
		if d2 < best {
			best = d2
			ctl.arrow_aim_x = dx
			ctl.arrow_aim_y = dy
		}
		if d2 < 120.0 * 120.0 {
			ctl.move_x -= dx * 0.02
			ctl.move_y -= dy * 0.02
		}
	}
	ctl.is_arrow_aiming = best < 1e9
	ctl.is_firing = ctl.is_arrow_aiming
}

fn read_controls(inp &input.Input) Controls {
	ctl := Controls{
		mouse_x: inp.pointer_x()
		mouse_y: inp.pointer_y()
	}
	if inp.key_down(.key_a) {
		ctl.move_x -= 1.0
	}
	if inp.key_down(.key_d) {
		ctl.move_x += 1.0
	}
	if inp.key_down(.key_w) {
		ctl.move_y -= 1.0
	}
	if inp.key_down(.key_s) {
		ctl.move_y += 1.0
	}
	if ctl.move_x != 0.0 && ctl.move_y != 0.0 {
		ctl.move_x *= 0.7071
		ctl.move_y *= 0.7071
	}
	if inp.key_down(.key_left) {
		ctl.arrow_aim_x -= 1.0
	}
	if inp.key_down(.key_right) {
		ctl.arrow_aim_x += 1.0
	}
	if inp.key_down(.key_up) {
		ctl.arrow_aim_y -= 1.0
	}
	if inp.key_down(.key_down) {
		ctl.arrow_aim_y += 1.0
	}
	ctl.is_arrow_aiming = ctl.arrow_aim_x != 0.0 || ctl.arrow_aim_y != 0.0
	ctl.is_firing = inp.button_down(.mouse_left) || ctl.is_arrow_aiming
	return ctl
}

fn send_mouse_button(inp &input.Input, button input.MouseButton, down bool) {
	if inp.button_down(button) != down {
		inp.send_mouse_button(button, down)
	}
}

fn main() {
	if !sdl.init(sdl.init_video | sdl.init_audio) {
		panic('SDL init failed')
		return
	}
	win :&sdl.Window: nil
	ren :&sdl.Renderer: nil
	if !sdl.create_window_and_renderer(c'NEON WARP', win_w, win_h, 0, &win, &ren) {
		panic('SDL could not create the window')
		return
	}
	sdl.show_window(win)
	$if @d.auto_quit {
		sdl.set_render_vsync(ren, 0)
	} $else {
		sdl.set_render_vsync(ren, 1)
	}
	sdl.set_render_draw_blend_mode(ren, sdl.blendmode_add)
	sdl.hide_cursor()

	frame_arena := mem.make_arena(cap: 64 * 1024)
	context.temp_allocator = frame_arena.allocator()
	audio_arena := mem.make_arena(cap: u64(audio_buf_bytes) + 1024)
	audio_buf := audio_arena.allocator().alloc(u64(audio_buf_bytes))
	audio_stream := audio_open()
	mix_buf := []f32{len: audio_buf_samples}
	song := &Song{}

	gm := &Game{
		bullets:   []Bullet{len: max_bullets}
		enemies:   []Enemy{len: max_enemies}
		particles: []Particle{len: max_particles}
		rings:     []Ring{len: max_rings}
		grid:      []GridPt{cap: grid_cols * grid_rows}
		voices:    []Voice{len: max_voices}
		banner:    ''
	}
	grid_init(&gm.grid)
	gx := &Gfx{
		ren: ren
	}

	defer {
		if audio_stream != nil {
			sdl.destroy_audio_stream(audio_stream)
		}
		gm.bullets.free()
		gm.enemies.free()
		gm.particles.free()
		gm.rings.free()
		gm.grid.free()
		gm.voices.free()
		mix_buf.free()
		audio_arena.free()
		frame_arena.free()
		sdl.destroy_renderer(ren)
		sdl.destroy_window(win)
		sdl.quit()
	}

	inp := input.make(event_queue_size: 64) or { panic(err.msg()) }
	defer {
		inp.free()
	}
	ev := sdl.Event{}
	acc := f32(0)
	last := sdl.get_ticks()
	start_ticks := last

	for {
		frame_arena.reset()
		now :: sdl.get_ticks()
		dt :: clampf(f32(now - last) / 1000.0, 0.0, 0.05)
		last = now
		$if @d.auto_quit {
			if f32(now - start_ticks) >= f32(@d.auto_quit) * 1000.0 {
				break
			}
		}

		inp.new_frame()
		inp.clear()
		quit := false
		for sdl.poll_event(&ev) {
			if ev.type == sdl.event_quit {
				quit = true
			} else if ev.type == sdl.event_key_down || ev.type == sdl.event_key_up {
				if !ev.key.repeat {
					inp.send_key(input.key_from_usb_hid(int(ev.key.scancode)), ev.key.down)
				}
			}
		}
		mx := f32(0)
		my := f32(0)
		buttons :: sdl.get_mouse_state(&mx, &my)
		inp.send_mouse_move(mx, my)
		send_mouse_button(&inp, .mouse_left, (buttons & sdl.button_left_mask) != 0)
		send_mouse_button(&inp, .mouse_right, (buttons & sdl.button_right_mask) != 0)
		if quit || inp.key_down(.key_esc) {
			break
		}

		ctl := read_controls(&inp)
		start_pressed :: inp.key_pressed(.key_enter) || inp.button_pressed(.mouse_left)
		bomb_pressed :: inp.key_pressed(.key_space) || inp.button_pressed(.mouse_right)
		pause_pressed :: inp.key_pressed(.key_p)

		$if @d.autoplay {
			if gm.state == .title || gm.state == .over {
				gm.start()
			}
			bot_controls(gm, &ctl)
		}

		if gm.state == .title || gm.state == .over {
			if start_pressed {
				gm.start()
			}
		} else if gm.state == .play {
			if pause_pressed {
				gm.is_paused = !gm.is_paused
			}
			if bomb_pressed {
				gm.bomb()
			}
		}

		if !gm.is_paused {
			acc += dt
			for acc >= step_dt {
				gm.update(&ctl, step_dt)
				acc -= step_dt
			}
		}

		song.has_lead = gm.state == .play && gm.game_time > 30.0
		audio_tick(audio_stream, audio_buf, &mix_buf, &gm.voices, song, gm.state == .play || gm.state == .dead)
		if song.unread_beats > 0 {
			song.unread_beats = 0
			if gm.state == .play && !gm.is_paused {
				grid_push(gm.grid, f32(win_w) * 0.5, f32(win_h) * 0.5, 25.0, 700.0)
			}
		}

		sdl.set_render_draw_color(ren, 3, 3, 10, 255)
		sdl.render_clear(ren)
		gx.offset_x = (frand() * 2.0 - 1.0) * gm.shake * 12.0
		gx.offset_y = (frand() * 2.0 - 1.0) * gm.shake * 12.0
		draw_world(gx, gm, &ctl)
		gx.offset_x = 0.0
		gx.offset_y = 0.0
		draw_hud(gx, gm)
		if gm.flash > 0.0 {
			f := int(gm.flash * 120.0)
			gx.color(f, f, f)
			full := sdl.FRect{
				x: 0.0
				y: 0.0
				w: f32(win_w)
				h: f32(win_h)
			}
			sdl.render_fill_rect(ren, &full)
		}

		$if @d.shot {
			if gm.clock >= f32(@d.shot) {
				surf := sdl.render_read_pixels(ren, nil)
				if surf != nil {
					sdl.save_bmp(surf, c'shot.bmp')
					sdl.destroy_surface(surf)
				}
				println('score ${gm.score}  lives ${gm.lives}  time ${gm.game_time}')
				break
			}
		}

		sdl.render_present(ren)
	}
}
