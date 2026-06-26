// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// A Breakout (game) clone written in W using SDL3
//
// Controls:
//   ARROWS / MOUSE : move paddle
//   SPACE / LMB    : launch a stuck ball / dismiss splash / start round
//   P              : pause toggle
//   R              : restart from title at any time
//   ESC            : quit
//
// Power-ups:
//   E (green)  : Expand paddle for a few seconds
//   S (cyan)   : Slow the ball(s) for a few seconds
//   L (red)    : +1 life
//   M (yellow) : Multiple balls
$import mem

libsdl :: $library './libSDL3.so'
libc :: $system_library 'libc'

$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

// ---------------- SDL bindings ----------------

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

@[foreign: libsdl]
struct SDL_AudioSpec {
	format   SDL_AudioFormat
	channels int
	freq     int
}

// TODO: needs a C header parser:
// SDL_INIT_VIDEO (0x20) | SDL_INIT_AUDIO (0x10) = 0x30.
init_video_audio :: (1 << 5) | (1 << 4)

fn SDL_Init(flags u32) bool $foreign libsdl
fn SDL_Quit() $foreign libsdl
fn SDL_CreateWindowAndRenderer(title &char, w int, h int, flags u64, win &&SDL_Window, ren &&SDL_Renderer) bool $foreign libsdl
fn SDL_ShowWindow(window &SDL_Window) $foreign libsdl
fn SDL_DestroyWindow(window &SDL_Window) $foreign libsdl

fn SDL_DestroyRenderer(renderer &SDL_Renderer) $foreign libsdl
fn SDL_SetRenderVSync(ren &SDL_Renderer, vsync int) bool $foreign libsdl
fn SDL_SetRenderDrawBlendMode(ren &SDL_Renderer, mode u32) bool $foreign libsdl
fn SDL_GetTicks() u64 $foreign libsdl
fn SDL_PumpEvents() $foreign libsdl
fn SDL_SetRenderDrawColor(ren &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl
fn SDL_RenderClear(ren &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderFillRect(ren &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl
fn SDL_RenderPresent(ren &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderDebugText(ren &SDL_Renderer, x f32, y f32, str &char) bool $foreign libsdl
fn SDL_GetMouseState(x &f32, y &f32) int $foreign libsdl
fn SDL_GetKeyboardState(numkeys &int) &u8 $foreign libsdl
fn SDL_PollEvent(event &void) bool $foreign libsdl

fn SDL_OpenAudioDeviceStream(devid u32, spec &SDL_AudioSpec, cb &void, ud &void) &SDL_AudioStream $foreign libsdl
fn SDL_PutAudioStreamData(stream &SDL_AudioStream, buf &void, len int) bool $foreign libsdl
fn SDL_ResumeAudioStreamDevice(stream &SDL_AudioStream) bool $foreign libsdl
fn SDL_DestroyAudioStream(stream &SDL_AudioStream) $foreign libsdl

// SDL_EVENT_QUIT == 0x100
event_quit_b0 :: 0
event_quit_b1 :: 1

// TODO: needs a C header parser:
// SDL_BLENDMODE_BLEND = 1 enables alpha blending for translucent rects
blend_alpha :: 1

// SDL3 scancodes
// TODO: how should we handle these?
key_a :: 4
key_d :: 7
key_p :: 19
key_r :: 21
key_space :: 44
key_escape :: 41
key_return :: 40
key_right :: 79
key_left :: 80

fn malloc(size int) &void $foreign libc
fn free(ptr &void) $foreign libc

// ---------------- libc + math helpers ----------------

fn rand() int $foreign libc
fn srand(seed u32) $foreign libc

// TODO: add to W `math`
fn iabs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

// TODO: add to W `rand`
// frand returns a float in `[0.0, 1.0)`.
fn frand() f32 {
	return f32(iabs(rand()) % 100000) / 100000.0
}

// fsigned returns a float in `[-1.0, 1.0)`.
fn fsigned() f32 {
	return frand() * 2.0 - 1.0
}

// u8_clamp clamps `x` to the `[0, 255]` range and returns it as a `u8`.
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

// TODO: use/add from W's `math`:
pi :: f32(3.1415927)
twopi :: f32(6.2831853)
halfpi :: f32(1.5707963)

// sinf_approx returns a Taylor approximation of `sin(x)` for `x` in roughly `[-pi, pi]`.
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

// cosf_approx returns a Taylor approximation of `cos(x)` derived from `sinf_approx`.
fn cosf_approx(x f32) f32 {
	return sinf_approx(x + halfpi)
}

// int_to_str formats `n` as a fixed-width, zero-padded decimal string of `width` characters.
fn int_to_str(n int, width int) string {
	v := n
	if v < 0 {
		v = 0
	}
	w := width
	if w > 10 {
		w = 10
	}
	if w < 1 {
		w = 1
	}
	buf := &u8(context.temp_allocator.alloc(u64(w + 1)))
	for i := 0; i < w; i++ {
		buf[w - 1 - i] = u8(48) + u8(v % 10)
		v = v / 10
	}
	buf[w] = u8(0)
	return string{
		str: buf
		len: u32(w)
	}
}

// ---------------- Game layout ----------------

win_w :: 800
win_h :: 600
play_top :: 40

brick_cols :: 12
brick_rows :: 6
brick_w :: 60
brick_h :: 20
brick_gap :: 4
brick_count :: 72
brick_stride_x :: brick_w + brick_gap
brick_stride_y :: brick_h + brick_gap
brick_field_w :: brick_cols * brick_w + (brick_cols - 1) * brick_gap
brick_offset_x :: (win_w - brick_field_w) / 2
field_top :: 70

paddle_y :: 555
paddle_h :: 12
base_paddle_w :: f32(100)
expand_paddle_w :: f32(160)

ball_size :: 12
max_balls :: 8

start_lives :: 3

title :: 'BRICK  BREAKER'
hint_start :: 'PRESS  SPACE  TO  PLAY'
hint_controls :: 'ARROWS / MOUSE : MOVE     SPACE : LAUNCH     P : PAUSE     R : RESTART     ESC : QUIT'
msg_pause :: '-- PAUSED --'
msg_pause_sub :: 'PRESS  P  TO  RESUME'
msg_gameover :: 'GAME  OVER'
msg_gameover_sub :: 'PRESS  SPACE  TO  RETRY'
msg_win :: 'STAGE  CLEARED!'
msg_win_sub :: 'PRESS  SPACE  FOR  NEXT  STAGE'

state_title :: 0
state_play :: 1
state_pause :: 2
state_gameover :: 3
state_clear :: 4

struct GameState {
	score        int = 0
	level        int = 1
	lives        int = start_lives
	combo        int = 1
	best_combo   int = 1
	state        int = state_title
	shake        f32 = 0.0
	flash        f32 = 0.0
	expand_timer f32 = 0.0
	slow_timer   f32 = 0.0
	paddle_x     f32 = f32(win_w / 2 - 50)
	paddle_w     f32 = base_paddle_w
}

struct Ball {
	x      f32
	y      f32
	vx     f32
	vy     f32
	speed  f32
	stuck  bool
	active bool
}

fn reset_balls(balls []Ball, paddle_x f32, paddle_w f32, speed f32) {
	for i := 0; i < balls.len; i++ {
		balls[i].active = false
		balls[i].stuck = false
	}
	balls[0].x = paddle_x + paddle_w * 0.5
	balls[0].y = f32(paddle_y) - f32(ball_size)
	balls[0].vx = 0.0
	balls[0].vy = 0.0
	balls[0].speed = speed
	balls[0].stuck = true
	balls[0].active = true
}

fn count_active_balls(balls []Ball) int {
	n := 0
	for i := 0; i < balls.len; i++ {
		if balls[i].active {
			n = n + 1
		}
	}
	return n
}

fn first_active_ball(balls []Ball) int {
	idx := -1
	for i := 0; i < balls.len; i++ {
		if balls[i].active {
			idx = i
			break
		}
	}
	return idx
}

fn spawn_extras(balls []Ball, src int, want int) {
	added := 0
	s := balls[src].speed
	for i := 0; i < balls.len; i++ {
		if added >= want {
			break
		}
		if balls[i].active {
			continue
		}
		ang := fsigned() * 0.9
		balls[i].active = true
		balls[i].stuck = false
		balls[i].x = balls[src].x
		balls[i].y = balls[src].y
		balls[i].speed = s
		balls[i].vx = s * sinf_approx(ang)
		balls[i].vy = -s * cosf_approx(ang)

		if balls[i].vy > -s * 0.4 {
			balls[i].vy = -s * 0.4
		}
		added = added + 1
	}
}

fn scale_ball_speeds(balls []Ball, factor f32) {
	for i := 0; i < balls.len; i++ {
		if balls[i].active {
			balls[i].vx = balls[i].vx * factor
			balls[i].vy = balls[i].vy * factor
			balls[i].speed = balls[i].speed * factor
		}
	}
}

max_particles :: 240
max_stars :: 80
max_powerups :: 16

struct Particle {
	x        f32
	y        f32
	vx       f32
	vy       f32
	life     f32
	max_life f32
	size     f32
	cr       u8
	cg       u8
	cb       u8
}

struct Star {
	x     f32
	y     f32
	speed f32
	phase f32
	base  u8
}

// ---------------- Power-ups ----------------

pup_expand :: 0
pup_slow :: 1
pup_life :: 2
pup_multi :: 3
pup_kinds :: 4

pup_w :: f32(28)
pup_h :: f32(14)
pup_fall :: f32(140)
pup_drop_pct :: 18

expand_dur :: f32(9.0)
slow_dur :: f32(8.0)
slow_factor :: f32(0.6)

struct Powerup {
	x      f32
	y      f32
	kind   int
	active bool
}

pup_letters :: [pup_kinds]string{'E', 'S', 'L', 'M'}

fn pup_color(kind int, channel int) u8 {
	if kind == pup_expand {
		if channel == 0 {
			return 80
		}
		if channel == 1 {
			return 220
		}
		return 90
	}
	if kind == pup_slow {
		if channel == 0 {
			return 80
		}
		if channel == 1 {
			return 200
		}
		return 240
	}
	if kind == pup_life {
		if channel == 0 {
			return 240
		}
		if channel == 1 {
			return 90
		}
		return 110
	}
	// pup_multi
	if channel == 0 {
		return 245
	}
	if channel == 1 {
		return 220
	}
	return 90
}

fn try_spawn_powerup(powerups []Powerup, x f32, y f32) {
	if iabs(rand()) % 100 >= pup_drop_pct {
		return
	}
	for i := 0; i < powerups.len; i++ {
		if !powerups[i].active {
			powerups[i].active = true
			powerups[i].x = x - pup_w * 0.5
			powerups[i].y = y - pup_h * 0.5
			powerups[i].kind = iabs(rand()) % pup_kinds
			return
		}
	}
}

fn update_powerups(powerups []Powerup, dt f32) {
	for i := 0; i < powerups.len; i++ {
		if powerups[i].active {
			powerups[i].y = powerups[i].y + pup_fall * dt
			if powerups[i].y > f32(win_h) {
				powerups[i].active = false
			}
		}
	}
}

fn reset_powerups(powerups []Powerup) {
	for i := 0; i < powerups.len; i++ {
		powerups[i].active = false
	}
}

fn catch_powerup(powerups []Powerup, paddle_x f32, paddle_w f32) int {
	for i := 0; i < powerups.len; i++ {
		if !powerups[i].active {
			continue
		}
		py := powerups[i].y
		if py + pup_h < f32(paddle_y) {
			continue
		}
		if py > f32(paddle_y) + f32(paddle_h) {
			continue
		}
		px := powerups[i].x
		if px + pup_w >= paddle_x && px <= paddle_x + paddle_w {
			kind := powerups[i].kind
			powerups[i].active = false
			return kind
		}
	}
	return -1
}

// ---------------- Drawing primitives ----------------

// draw_solid sets the draw colour and renders one filled rect.
fn draw_solid(ren &SDL_Renderer, x f32, y f32, w f32, h f32, r u8, g u8, b u8, a u8) {
	SDL_SetRenderDrawColor(ren, r, g, b, a)
	rect := SDL_FRect{x: x, y: y, w: w, h: h}
	SDL_RenderFillRect(ren, rect)
}

fn brick_x(column int) f32 {
	return f32(brick_offset_x + column * brick_stride_x)
}

fn brick_y(row int) f32 {
	return f32(field_top + row * brick_stride_y)
}

brick_row_r :: [brick_rows]u8{u8(245), u8(245), u8(245), u8(80), u8(80), u8(180)}
brick_row_g :: [brick_rows]u8{u8(80), u8(160), u8(220), u8(220), u8(140), u8(110)}
brick_row_b :: [brick_rows]u8{u8(90), u8(80), u8(80), u8(120), u8(245), u8(240)}

row_score_table :: [brick_rows]int{70, 50, 40, 30, 20, 10}

fn brick_rgb(row int, channel int) u8 {
	// Channel 0=r, 1=g, 2=b.
	if channel == 0 {
		return brick_row_r[row]
	}
	if channel == 1 {
		return brick_row_g[row]
	}
	return brick_row_b[row]
}

fn row_score(row int) int {
	return row_score_table[row]
}

fn draw_background(ren &SDL_Renderer, ox f32, oy f32) {
	draw_solid(ren, 0.0 + ox, 0.0 + oy, f32(win_w), f32(win_h) * 0.45, 12, 14, 36, 255)
	draw_solid(ren, 0.0 + ox, f32(win_h) * 0.45 + oy, f32(win_w), f32(win_h) * 0.30, 8, 10, 28, 255)
	draw_solid(ren, 0.0 + ox, f32(win_h) * 0.75 + oy, f32(win_w), f32(win_h) * 0.25, 4, 6, 18, 255)
}

fn draw_brick_at(ren &SDL_Renderer, x f32, y f32, w f32, h f32, r u8, g u8, b u8) {
	draw_solid(ren, x, y, w, h, r, g, b, 255)
	draw_solid(ren, x, y, w, 3.0, u8_clamp(int(r) + 60), u8_clamp(int(g) + 60), u8_clamp(int(b) + 60), 255)
	draw_solid(ren, x, y + h - 3.0, w, 3.0, u8_clamp(int(r) - 50), u8_clamp(int(g) - 50), u8_clamp(int(b) - 50), 255)
}

fn draw_bricks(ren &SDL_Renderer, alive []int, ox f32, oy f32) {
	for row := 0; row < brick_rows; row++ {
		cr := brick_rgb(row, 0)
		cg := brick_rgb(row, 1)
		cb := brick_rgb(row, 2)
		y := brick_y(row) + oy
		row_base := row * brick_cols
		for col := 0; col < brick_cols; col++ {
			if alive[row_base + col] == 1 {
				x := brick_x(col) + ox
				draw_brick_at(ren, x, y, f32(brick_w), f32(brick_h), cr, cg, cb)
			}
		}
	}
}

fn draw_hud(ren &SDL_Renderer, score int, level int, lives int, combo int, best_combo int) {
	draw_solid(ren, 0.0, 0.0, f32(win_w), f32(play_top - 4), 24, 26, 50, 255)

	SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
	SDL_RenderDebugText(ren, 12.0, 8.0, c'SCORE')
	score_text := int_to_str(score, 7)
	SDL_RenderDebugText(ren, 12.0, 22.0, score_text.str)

	SDL_RenderDebugText(ren, 140.0, 8.0, c'STAGE')
	stage_text := int_to_str(level, 3)
	SDL_RenderDebugText(ren, 140.0, 22.0, stage_text.str)

	SDL_RenderDebugText(ren, 230.0, 8.0, c'COMBO')
	combo_text := int_to_str(combo, 3)
	SDL_RenderDebugText(ren, 230.0, 22.0, combo_text.str)

	SDL_RenderDebugText(ren, 320.0, 8.0, c'BEST')
	best_text := int_to_str(best_combo, 3)
	SDL_RenderDebugText(ren, 320.0, 22.0, best_text.str)

	SDL_RenderDebugText(ren, 700.0, 8.0, c'LIVES')
	for i := 0; i < lives; i++ {
		draw_solid(ren, 702.0 + f32(i) * 18.0, 24.0, 14.0, 6.0, 240, 240, 255, 255)
		draw_solid(ren, 704.0 + f32(i) * 18.0, 25.0, 10.0, 1.5, 110, 170, 255, 255)
	}
}

fn draw_powerup_status(ren &SDL_Renderer, expand_timer f32, slow_timer f32) {
	x := f32(420)
	if expand_timer > 0.0 {
		draw_solid(ren, x, 10.0, 18.0, 18.0, 80, 220, 90, 255)
		SDL_SetRenderDrawColor(ren, 20, 20, 30, 255)
		SDL_RenderDebugText(ren, x + 6.0, 14.0, c'E')
		SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
		t := int_to_str(int(expand_timer + 0.5), 2)
		SDL_RenderDebugText(ren, x + 22.0, 14.0, t.str)
		x = x + 60.0
	}
	if slow_timer > 0.0 {
		draw_solid(ren, x, 10.0, 18.0, 18.0, 80, 200, 240, 255)
		SDL_SetRenderDrawColor(ren, 20, 20, 30, 255)
		SDL_RenderDebugText(ren, x + 6.0, 14.0, c'S')
		SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
		t := int_to_str(int(slow_timer + 0.5), 2)
		SDL_RenderDebugText(ren, x + 22.0, 14.0, t.str)
	}
}

fn draw_paddle(ren &SDL_Renderer, paddle_x f32, paddle_w f32, ox f32, oy f32) {
	draw_solid(ren, paddle_x + ox, f32(paddle_y) + oy, paddle_w, f32(paddle_h), 230, 230, 250, 255)
	draw_solid(ren, paddle_x + 2.0 + ox, f32(paddle_y) + 2.0 + oy, paddle_w - 4.0, 3.0, 120, 180, 255, 255)
}

// 12x12 pixel ball silhouette
ball_row_widths :: [ball_size]int{4, 8, 10, 10, 12, 12, 12, 12, 10, 10, 8, 4}

fn draw_ball_at(ren &SDL_Renderer, bx f32, by f32) {
	for r := 0; r < ball_row_widths.len; r++ {
		w := f32(ball_row_widths[r])
		xo := (f32(ball_size) - w) * 0.5
		draw_solid(ren, bx + xo, by + f32(r), w, 1.0, 255, 240, 120, 255)
	}
	// Specular highlight
	draw_solid(ren, bx + 3.0, by + 2.0, 2.0, 2.0, 255, 255, 255, 255)
}

fn draw_balls(ren &SDL_Renderer, balls []Ball, ox f32, oy f32) {
	for i := 0; i < balls.len; i++ {
		if balls[i].active {
			draw_ball_at(ren, balls[i].x + ox, balls[i].y + oy)
		}
	}
}

fn draw_powerups(ren &SDL_Renderer, powerups []Powerup, ox f32, oy f32) {
	for i := 0; i < powerups.len; i++ {
		if !powerups[i].active {
			continue
		}
		kind := powerups[i].kind
		cr := pup_color(kind, 0)
		cg := pup_color(kind, 1)
		cb := pup_color(kind, 2)
		px := powerups[i].x + ox
		py := powerups[i].y + oy
		draw_solid(ren, px, py, pup_w, pup_h, cr, cg, cb, 255)
		draw_solid(ren, px, py, pup_w, 2.0, u8_clamp(int(cr) + 50), u8_clamp(int(cg) + 50), u8_clamp(int(cb) + 50), 255)
		draw_solid(ren, px, py + pup_h - 2.0, pup_w, 2.0, u8_clamp(int(cr) - 40), u8_clamp(int(cg) - 40), u8_clamp(int(cb) - 40), 255)
		SDL_SetRenderDrawColor(ren, 20, 20, 30, 255)
		SDL_RenderDebugText(ren, px + pup_w * 0.5 - 3.0, py + pup_h * 0.5 - 4.0, pup_letters[kind].str)
	}
}

fn draw_title_screen(ren &SDL_Renderer) {
	draw_solid(ren, 0.0, 0.0, f32(win_w), f32(win_h), 0, 0, 0, 170)
	SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
	SDL_RenderDebugText(ren, f32(win_w / 2 - 56), 180.0, title.str)
	SDL_SetRenderDrawColor(ren, 200, 220, 255, 255)
	SDL_RenderDebugText(ren, f32(win_w / 2 - 88), 280.0, hint_start.str)
	SDL_SetRenderDrawColor(ren, 140, 140, 200, 255)
	SDL_RenderDebugText(ren, 10.0, f32(win_h - 24), hint_controls.str)
}

fn draw_overlay(ren &SDL_Renderer, line1 string, line2 string) {
	draw_solid(ren, 0.0, 0.0, f32(win_w), f32(win_h), 0, 0, 0, 170)
	SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
	SDL_RenderDebugText(ren, f32(win_w / 2 - 40), 250.0, line1.str)
	SDL_SetRenderDrawColor(ren, 200, 220, 255, 255)
	SDL_RenderDebugText(ren, f32(win_w / 2 - 110), 290.0, line2.str)
}

fn draw_state_overlay(ren &SDL_Renderer, state int) {
	if state == state_title {
		draw_title_screen(ren)
	} else if state == state_pause {
		draw_overlay(ren, msg_pause, msg_pause_sub)
	} else if state == state_gameover {
		draw_overlay(ren, msg_gameover, msg_gameover_sub)
	} else if state == state_clear {
		draw_overlay(ren, msg_win, msg_win_sub)
	}
}

fn draw_flash(ren &SDL_Renderer, flash f32) {
	if flash > 0.0 {
		alpha := flash
		if alpha > 1.0 {
			alpha = 1.0
		}
		draw_solid(ren, 0.0, 0.0, f32(win_w), f32(win_h), 255, 255, 255, u8(alpha * 200.0))
	}
}

// ---------------- Particle pool ----------------

fn dead_slot(particles []Particle) int {
	idx := -1
	for i := 0; i < particles.len; i++ {
		if particles[i].life <= 0.0 {
			idx = i
			break
		}
	}
	return idx
}

fn spawn_particle(particles []Particle, x f32, y f32, vx f32, vy f32, life f32, size f32, cr u8, cg u8, cb u8) {
	idx := dead_slot(particles)
	if idx < 0 {
		return
	}
	particles[idx].x = x
	particles[idx].y = y
	particles[idx].vx = vx
	particles[idx].vy = vy
	particles[idx].life = life
	particles[idx].max_life = life
	particles[idx].size = size
	particles[idx].cr = cr
	particles[idx].cg = cg
	particles[idx].cb = cb
}

fn spawn_brick_particles(particles []Particle, x f32, y f32, cr u8, cg u8, cb u8) {
	for i := 0; i < 16; i++ {
		ang := fsigned() * pi
		spd := 70.0 + frand() * 220.0
		vx := sinf_approx(ang) * spd
		vy := cosf_approx(ang) * spd - 40.0
		life := 0.45 + frand() * 0.5
		size := 2.0 + frand() * 2.5
		spawn_particle(particles, x, y, vx, vy, life, size, cr, cg, cb)
	}
}

fn spawn_wall_particles(particles []Particle, x f32, y f32) {
	for i := 0; i < 6; i++ {
		vx := fsigned() * 90.0
		vy := fsigned() * 90.0
		life := 0.25 + frand() * 0.3
		spawn_particle(particles, x, y, vx, vy, life, 2.0, 180, 200, 255)
	}
}

fn spawn_paddle_particles(particles []Particle, x f32, y f32) {
	for i := 0; i < 8; i++ {
		vx := fsigned() * 120.0
		vy := -40.0 - frand() * 140.0
		life := 0.3 + frand() * 0.3
		spawn_particle(particles, x, y, vx, vy, life, 2.0, 255, 240, 180)
	}
}

fn spawn_death_particles(particles []Particle, x f32, y f32) {
	for i := 0; i < 32; i++ {
		ang := fsigned() * pi
		spd := 100.0 + frand() * 240.0
		vx := sinf_approx(ang) * spd
		vy := cosf_approx(ang) * spd
		life := 0.5 + frand() * 0.5
		size := 2.0 + frand() * 2.5
		spawn_particle(particles, x, y, vx, vy, life, size, 255, 110, 110)
	}
}

fn spawn_ball_trail(particles []Particle, cx f32, cy f32, vx f32, vy f32) {
	jx := fsigned() * 0.6
	jy := fsigned() * 0.6
	spawn_particle(particles, cx + jx, cy + jy, vx * -0.05, vy * -0.05, 0.22, 3.0, 255, 240, 120)
}

fn spawn_brick_flash(particles []Particle, x f32, y f32) {
	for i := 0; i < 4; i++ {
		jx := fsigned() * 8.0
		jy := fsigned() * 4.0
		spawn_particle(particles, x + jx, y + jy, 0.0, 0.0, 0.18, 6.0, 255, 255, 220)
	}
}

fn spawn_powerup_sparks(particles []Particle, x f32, y f32, cr u8, cg u8, cb u8) {
	for i := 0; i < 10; i++ {
		ang := fsigned() * pi
		spd := 60.0 + frand() * 140.0
		vx := sinf_approx(ang) * spd
		vy := cosf_approx(ang) * spd - 80.0
		life := 0.35 + frand() * 0.4
		spawn_particle(particles, x, y, vx, vy, life, 3.0, cr, cg, cb)
	}
}

fn update_particles(particles []Particle, dt f32) {
	for i := 0; i < particles.len; i++ {
		if particles[i].life > 0.0 {
			particles[i].vy = particles[i].vy + 240.0 * dt
			particles[i].x = particles[i].x + particles[i].vx * dt
			particles[i].y = particles[i].y + particles[i].vy * dt
			particles[i].life = particles[i].life - dt
		}
	}
}

fn draw_particles(ren &SDL_Renderer, particles []Particle, ox f32, oy f32) {
	for i := 0; i < particles.len; i++ {
		if particles[i].life > 0.0 {
			t := particles[i].life / particles[i].max_life
			a := u8(t * 255.0)
			draw_solid(ren, particles[i].x + ox, particles[i].y + oy, particles[i].size, particles[i].size, particles[i].cr, particles[i].cg, particles[i].cb, a)
		}
	}
}

// ---------------- Starfield ----------------

fn init_stars(stars []Star) {
	for i := 0; i < stars.len; i++ {
		stars[i].x = frand() * f32(win_w)
		stars[i].y = f32(play_top) + frand() * f32(win_h - play_top)
		stars[i].speed = 6.0 + frand() * 22.0
		stars[i].phase = frand() * twopi
		stars[i].base = u8(70 + int(frand() * 120.0))
	}
}

fn update_stars(stars []Star, dt f32) {
	for i := 0; i < stars.len; i++ {
		stars[i].y = stars[i].y + stars[i].speed * dt
		p := stars[i].phase + dt * (1.5 + stars[i].speed * 0.05)
		if p > twopi {
			p = p - twopi
		}
		stars[i].phase = p
		if stars[i].y > f32(win_h) {
			stars[i].y = f32(play_top)
			stars[i].x = frand() * f32(win_w)
		}
	}
}

fn draw_stars(ren &SDL_Renderer, stars []Star, ox f32, oy f32) {
	for i := 0; i < stars.len; i++ {
		flicker := sinf_approx(stars[i].phase) * 0.5 + 0.5
		b := u8_clamp(int(stars[i].base) + int(flicker * 90.0))
		draw_solid(ren, stars[i].x + ox, stars[i].y + oy, 2.0, 2.0, b, b, b, 255)
	}
}

// ---------------- Brick field ----------------

fn reset_field(alive []int, level int) {
	gap_pattern := level % 4
	for r := 0; r < brick_rows; r++ {
		for c := 0; c < brick_cols; c++ {
			idx := r * brick_cols + c
			a := 1
			if gap_pattern == 1 && (c == 0 || c == brick_cols - 1) {
				a = 0
			}
			if gap_pattern == 2 && (r + c) % 3 == 0 {
				a = 0
			}
			if gap_pattern == 3 && r == brick_rows - 1 && (c == brick_cols / 2 - 1 || c == brick_cols / 2) {
				a = 0
			}
			alive[idx] = a
		}
	}
}

fn count_alive(alive []int) int {
	n := 0
	for i := 0; i < alive.len; i++ {
		if alive[i] == 1 {
			n = n + 1
		}
	}
	return n
}

// ---------------- Composite frame renderer ----------------

fn render_frame(ren &SDL_Renderer, gs &GameState, alive []int, stars []Star, particles []Particle, powerups []Powerup, balls []Ball) {
	SDL_SetRenderDrawColor(ren, 0, 0, 0, 255)
	SDL_RenderClear(ren)

	ox := fsigned() * gs.shake
	oy := fsigned() * gs.shake

	draw_background(ren, ox, oy)
	draw_stars(ren, stars, ox, oy)
	draw_hud(ren, gs.score, gs.level, gs.lives, gs.combo, gs.best_combo)
	draw_powerup_status(ren, gs.expand_timer, gs.slow_timer)

	draw_solid(ren, 0.0 + ox, f32(play_top) + oy, f32(win_w), 2.0, 70, 80, 130, 255)

	draw_bricks(ren, alive, ox, oy)
	draw_paddle(ren, gs.paddle_x, gs.paddle_w, ox, oy)
	draw_balls(ren, balls, ox, oy)
	draw_powerups(ren, powerups, ox, oy)
	draw_particles(ren, particles, ox, oy)
	draw_state_overlay(ren, gs.state)
	draw_flash(ren, gs.flash)

	SDL_RenderPresent(ren)
}

// ---------------- 8-bit audio synth ----------------

sample_rate :: 22050
audio_buf_samples :: 4096
audio_buf_bytes :: audio_buf_samples * 2
max_voices :: 6

// TODO: get value of this from SDL?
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

fn audio_open() &SDL_AudioStream {
	spec := SDL_AudioSpec{
		format:   .s16le
		channels: 1
		freq:     sample_rate
	}
	stream := SDL_OpenAudioDeviceStream(sdl_audio_device_default_playback, spec, nil, nil)
	if stream == nil {
		eprintln('Audio stream failed to open')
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

fn (voices []Voice) play(waveform int, freq f32, slide f32, amp f32, decay_seconds f32, life_seconds f32, pw f32) {
	i := voices.pick()
	voices[i].active = true
	voices[i].waveform = waveform
	voices[i].freq = freq
	voices[i].freq_slide = slide
	voices[i].pulse_w = pw
	voices[i].phase = 0.0
	voices[i].amp = amp
	voices[i].decay = decay_seconds
	voices[i].life = life_seconds
}

fn sfx_paddle(voices []Voice) {
	voices.play(wave_triangle, 220.0, 0.0, 0.8, 20.0, 0.10, 0.5)
}

fn sfx_wall(voices []Voice) {
	voices.play(wave_pulse, 360.0, 0.0, 0.55, 26.0, 0.07, 0.5)
}

fn sfx_brick(voices []Voice, row int) {
	f := 520.0 + f32(brick_rows - 1 - row) * 130.0
	voices.play(wave_pulse, f, -260.0, 0.8, 14.0, 0.13, 0.5)
}

fn sfx_launch(voices []Voice) {
	voices.play(wave_pulse, 180.0, 900.0, 0.65, 10.0, 0.20, 0.5)
}

fn sfx_death(voices []Voice) {
	voices.play(wave_pulse, 280.0, -260.0, 0.9, 4.0, 0.7, 0.5)
	voices.play(wave_noise, 0.0, 0.0, 0.5, 5.0, 0.35, 0.5)
}

fn sfx_clear(voices []Voice) {
	voices.play(wave_pulse, 660.0, 400.0, 0.8, 6.0, 0.45, 0.25)
}

fn sfx_powerup(voices []Voice) {
	voices.play(wave_triangle, 440.0, 900.0, 0.7, 8.0, 0.25, 0.5)
	voices.play(wave_pulse, 660.0, 0.0, 0.4, 12.0, 0.18, 0.25)
}

fn audio_tick(stream &SDL_AudioStream, buf &void, mix_buf []f32, voices []Voice, dt f32) {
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
	inv_sr := f32(1.0) / f32(sample_rate)

	for i := 0; i < n; i++ {
		mix_buf[i] = 0.0
	}

	for v := 0; v < voices.len; v++ {
		if !voices[v].active {
			continue
		}
		// Cache voice state
		phase := voices[v].phase
		freq := voices[v].freq
		slide_step := voices[v].freq_slide * inv_sr
		amp := voices[v].amp
		decay_step := voices[v].decay * inv_sr
		life := voices[v].life
		pw := voices[v].pulse_w
		wf := voices[v].waveform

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
		si := int(m * 32000.0)
		bits := si & 0xFFFF
		buf[i * 2] = bits & 0xFF
		buf[i * 2 + 1] = (bits >> 8) & 0xFF
	}
	SDL_PutAudioStreamData(stream, buf, n * 2)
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
	SDL_SetRenderVSync(ren, 1)
	SDL_SetRenderDrawBlendMode(ren, blend_alpha)

	srand(u32(SDL_GetTicks()))

	// Brick life state (1 = alive, 0 = destroyed)
	alive := []int{}
	for i := 0; i < brick_count; i++ {
		alive << 0
	}

	particles := []Particle{}
	for i := 0; i < max_particles; i++ {
		particles << Particle{}
	}

	stars := []Star{}
	for i := 0; i < max_stars; i++ {
		stars << Star{}
	}
	init_stars(stars)

	powerups := []Powerup{}
	for i := 0; i < max_powerups; i++ {
		powerups << Powerup{}
	}

	// TODO: fix this:
	// SDL_Event buffer for window-close polling.
	// SDL3 `SDL_Event` is a X-byte union but we only read the leading 32-bit `type` field
	event_buf := malloc(256)
	should_quit := false

	audio_stream := audio_open()
	audio_buf := malloc(audio_buf_bytes)
	mix_buf := []f32{}
	for i := 0; i < audio_buf_samples; i++ {
		mix_buf << 0.0
	}
	voices := []Voice{}
	for i := 0; i < max_voices; i++ {
		voices << Voice{}
	}

	keys := SDL_GetKeyboardState(nil)

	gs := &GameState{}

	balls := []Ball{}
	for i := 0; i < max_balls; i++ {
		balls << Ball{}
	}

	base_speed := f32(360)
	reset_balls(balls, gs.paddle_x, gs.paddle_w, base_speed)

	reset_field(alive, gs.level)
	bricks_alive := count_alive(alive)

	slow_active := false

	prev_mx := f32(-1)
	prev_space := false
	prev_mouse_left := false
	prev_p := false
	prev_r := false

	frame_arena := mem.make_arena(64 * 1024)
	context.temp_allocator = frame_arena.allocator()

	last_tick := SDL_GetTicks()
	$if @d.auto_quit {
		start_ticks := SDL_GetTicks()
	}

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

		SDL_PumpEvents()

		for SDL_PollEvent(event_buf) {
			// TODO: fix this unsafe mess
			if event_buf[0] == event_quit_b0 && event_buf[1] == event_quit_b1 {
				should_quit = true
			}
		}
		if should_quit || keys[key_escape] > 0 {
			break
		}

		space_now := keys[key_space] > 0 || keys[key_return] > 0
		space_pressed := space_now && !prev_space
		prev_space = space_now

		p_now := keys[key_p] > 0
		p_pressed := p_now && !prev_p
		prev_p = p_now

		r_now := keys[key_r] > 0
		r_pressed := r_now && !prev_r
		prev_r = r_now

		if r_pressed {
			gs.state = state_title
			gs.score = 0
			gs.level = 1
			gs.lives = start_lives
			gs.combo = 1
			gs.best_combo = 1
			gs.paddle_w = base_paddle_w
			base_speed = 360.0
			gs.expand_timer = 0.0
			gs.slow_timer = 0.0
			slow_active = false
			reset_powerups(powerups)
			reset_balls(balls, gs.paddle_x, gs.paddle_w, base_speed)
			reset_field(alive, gs.level)
			bricks_alive = count_alive(alive)
		}

		mx := f32(0)
		my := f32(0)
		mouse_buttons := SDL_GetMouseState(&mx, &my)
		mouse_moved := prev_mx >= 0.0 && mx != prev_mx
		prev_mx = mx

		mouse_left_now := (mouse_buttons & 1) != 0
		mouse_left_pressed := mouse_left_now && !prev_mouse_left
		prev_mouse_left = mouse_left_now
		if mouse_left_pressed {
			space_pressed = true
		}

		if gs.state == state_play {
			move := f32(0)
			if keys[key_left] > 0 || keys[key_a] > 0 {
				move = move - 1.0
			}
			if keys[key_right] > 0 || keys[key_d] > 0 {
				move = move + 1.0
			}
			if move != 0.0 {
				gs.paddle_x = gs.paddle_x + move * 520.0 * dt
			}
			if mouse_moved {
				gs.paddle_x = mx - gs.paddle_w * 0.5
			}
			if gs.paddle_x < 0.0 {
				gs.paddle_x = 0.0
			}
			if gs.paddle_x > f32(win_w) - gs.paddle_w {
				gs.paddle_x = f32(win_w) - gs.paddle_w
			}
		}

		if gs.state == state_title && space_pressed {
			gs.state = state_play
		} else if gs.state == state_play && p_pressed {
			gs.state = state_pause
		} else if gs.state == state_pause && p_pressed {
			gs.state = state_play
		} else if gs.state == state_gameover && space_pressed {
			gs.state = state_title
			gs.score = 0
			gs.level = 1
			gs.lives = start_lives
			gs.combo = 1
			gs.best_combo = 1
			gs.paddle_w = base_paddle_w
			base_speed = 360.0
			gs.expand_timer = 0.0
			gs.slow_timer = 0.0
			slow_active = false
			reset_powerups(powerups)
			reset_balls(balls, gs.paddle_x, gs.paddle_w, base_speed)
			reset_field(alive, gs.level)
			bricks_alive = count_alive(alive)
		} else if gs.state == state_clear && space_pressed {
			gs.state = state_play
			gs.level = gs.level + 1
			base_speed = base_speed + 35.0
			if base_speed > 720.0 {
				base_speed = 720.0
			}
			gs.paddle_w = base_paddle_w
			gs.expand_timer = 0.0
			gs.slow_timer = 0.0
			slow_active = false
			reset_powerups(powerups)
			reset_balls(balls, gs.paddle_x, gs.paddle_w, base_speed)
			gs.combo = 1
			reset_field(alive, gs.level)
			bricks_alive = count_alive(alive)
		}

		if gs.state == state_play {
			// Power-up timer decay
			if gs.expand_timer > 0.0 {
				gs.expand_timer = gs.expand_timer - dt
				if gs.expand_timer <= 0.0 {
					gs.expand_timer = 0.0
					gs.paddle_w = base_paddle_w
					if gs.paddle_x > f32(win_w) - gs.paddle_w {
						gs.paddle_x = f32(win_w) - gs.paddle_w
					}
				}
			}
			if gs.slow_timer > 0.0 {
				gs.slow_timer = gs.slow_timer - dt
				if gs.slow_timer <= 0.0 {
					gs.slow_timer = 0.0
					if slow_active {
						scale_ball_speeds(balls, 1.0 / slow_factor)
						slow_active = false
					}
				}
			}

			update_powerups(powerups, dt)

			// Catch falling power-ups (loop in case of multiple overlaps).
			caught := catch_powerup(powerups, gs.paddle_x, gs.paddle_w)
			for caught >= 0 {
				if caught == pup_expand {
					if gs.expand_timer <= 0.0 {
						gs.paddle_w = expand_paddle_w
						if gs.paddle_x > f32(win_w) - gs.paddle_w {
							gs.paddle_x = f32(win_w) - gs.paddle_w
						}
					}
					gs.expand_timer = expand_dur
				} else if caught == pup_slow {
					if !slow_active {
						scale_ball_speeds(balls, slow_factor)
						slow_active = true
					}
					gs.slow_timer = slow_dur
				} else if caught == pup_life {
					gs.lives = gs.lives + 1
					if gs.lives > 9 {
						gs.lives = 9
					}
				} else if caught == pup_multi {
					src := first_active_ball(balls)
					if src >= 0 {
						if balls[src].stuck {
							balls[src].stuck = false
							s := balls[src].speed
							balls[src].vx = s * 0.45
							balls[src].vy = -s * 0.9
							if frand() < 0.5 {
								balls[src].vx = -balls[src].vx
							}
						}
						spawn_extras(balls, src, 2)
					}
				}
				cr := pup_color(caught, 0)
				cg := pup_color(caught, 1)
				cb := pup_color(caught, 2)
				spawn_powerup_sparks(particles, gs.paddle_x + gs.paddle_w * 0.5, f32(paddle_y), cr, cg, cb)
				sfx_powerup(voices)
				caught = catch_powerup(powerups, gs.paddle_x, gs.paddle_w)
			}

			// Per-ball physics
			for bi := 0; bi < balls.len; bi++ {
				if !balls[bi].active {
					continue
				}

				if balls[bi].stuck {
					balls[bi].x = gs.paddle_x + gs.paddle_w * 0.5
					balls[bi].y = f32(paddle_y) - f32(ball_size)
					if space_pressed {
						balls[bi].stuck = false
						s := balls[bi].speed
						balls[bi].vx = s * 0.45
						balls[bi].vy = -s * 0.9
						if frand() < 0.5 {
							balls[bi].vx = -balls[bi].vx
						}
						sfx_launch(voices)
					}
					continue
				}

				balls[bi].x = balls[bi].x + balls[bi].vx * dt
				balls[bi].y = balls[bi].y + balls[bi].vy * dt

				bx_cache := balls[bi].x
				by_cache := balls[bi].y
				vx_cache := balls[bi].vx
				vy_cache := balls[bi].vy

				spawn_ball_trail(particles, bx_cache + f32(ball_size) * 0.5, by_cache + f32(ball_size) * 0.5, vx_cache, vy_cache)

				// Walls
				if balls[bi].x < 0.0 {
					balls[bi].x = 0.0
					balls[bi].vx = -balls[bi].vx
					gs.shake = gs.shake + 2.0
					spawn_wall_particles(particles, balls[bi].x, balls[bi].y + f32(ball_size) * 0.5)
					sfx_wall(voices)
				}
				if balls[bi].x + f32(ball_size) > f32(win_w) {
					balls[bi].x = f32(win_w) - f32(ball_size)
					balls[bi].vx = -balls[bi].vx
					gs.shake = gs.shake + 2.0
					spawn_wall_particles(particles, balls[bi].x + f32(ball_size), balls[bi].y + f32(ball_size) * 0.5)
					sfx_wall(voices)
				}
				if balls[bi].y < f32(play_top) {
					balls[bi].y = f32(play_top)
					balls[bi].vy = -balls[bi].vy
					gs.shake = gs.shake + 2.0
					spawn_wall_particles(particles, balls[bi].x + f32(ball_size) * 0.5, balls[bi].y)
					sfx_wall(voices)
				}

				// Ball lost (deactivate; group-level loss handled after the loop)
				if balls[bi].y > f32(win_h) {
					spawn_death_particles(particles, balls[bi].x + f32(ball_size) * 0.5, f32(paddle_y))
					balls[bi].active = false
					continue
				}

				// Paddle hit
				vy_now := balls[bi].vy
				by_now := balls[bi].y
				if vy_now > 0.0 && by_now + f32(ball_size) >= f32(paddle_y) && by_now < f32(paddle_y) + f32(paddle_h) {
					ball_cx := balls[bi].x + f32(ball_size) * 0.5
					if ball_cx >= gs.paddle_x && ball_cx <= gs.paddle_x + gs.paddle_w {
						rel := (ball_cx - (gs.paddle_x + gs.paddle_w * 0.5)) / (gs.paddle_w * 0.5)
						if rel < -1.0 {
							rel = -1.0
						}
						if rel > 1.0 {
							rel = 1.0
						}
						ang := rel * 1.05
						speed := balls[bi].speed
						balls[bi].vx = speed * sinf_approx(ang)
						balls[bi].vy = -speed * cosf_approx(ang)
						balls[bi].y = f32(paddle_y) - f32(ball_size) - 1.0
						gs.combo = 1
						gs.shake = gs.shake + 1.0
						spawn_paddle_particles(particles, ball_cx, f32(paddle_y))
						sfx_paddle(voices)
					}
				}

				// Brick collision (one brick per ball per frame)
				hit_row := -1
				hit_col := -1
				for r := 0; r < brick_rows; r++ {
					if hit_row >= 0 {
						break
					}
					for c := 0; c < brick_cols; c++ {
						idx := r * brick_cols + c
						if alive[idx] == 1 {
							bx := brick_x(c)
							by := brick_y(r)
							bw := f32(brick_w)
							bh := f32(brick_h)
							ballx := balls[bi].x
							bally := balls[bi].y
							if ballx + f32(ball_size) > bx && ballx < bx + bw && bally + f32(ball_size) > by && bally < by + bh {
								hit_row = r
								hit_col = c
								break
							}
						}
					}
				}
				if hit_row >= 0 {
					idx := hit_row * brick_cols + hit_col
					ball_cx := balls[bi].x + f32(ball_size) * 0.5
					ball_cy := balls[bi].y + f32(ball_size) * 0.5
					bx := brick_x(hit_col)
					by := brick_y(hit_row)
					bw := f32(brick_w)
					bh := f32(brick_h)
					bcx := bx + bw * 0.5
					bcy := by + bh * 0.5
					dx := ball_cx - bcx
					dy := ball_cy - bcy
					ax := dx
					if ax < 0.0 {
						ax = -ax
					}
					ay := dy
					if ay < 0.0 {
						ay = -ay
					}
					if ax / bw > ay / bh {
						balls[bi].vx = -balls[bi].vx
					} else {
						balls[bi].vy = -balls[bi].vy
					}
					gained := row_score(hit_row) * gs.combo
					alive[idx] = 0
					bricks_alive = bricks_alive - 1
					gs.score = gs.score + gained
					gs.combo = gs.combo + 1
					if gs.combo > gs.best_combo {
						gs.best_combo = gs.combo
					}
					gs.shake = gs.shake + 3.5
					br_cr := brick_rgb(hit_row, 0)
					br_cg := brick_rgb(hit_row, 1)
					br_cb := brick_rgb(hit_row, 2)
					spawn_brick_particles(particles, bcx, bcy, br_cr, br_cg, br_cb)
					spawn_brick_flash(particles, bcx, bcy)
					sfx_brick(voices, hit_row)
					try_spawn_powerup(powerups, bcx, bcy)
				}
			}

			// Resolve group-level outcomes after stepping every ball.
			if bricks_alive <= 0 {
				gs.state = state_clear
				gs.flash = 0.5
				sfx_clear(voices)
			} else if count_active_balls(balls) == 0 {
				gs.lives = gs.lives - 1
				gs.combo = 1
				gs.shake = gs.shake + 14.0
				gs.flash = 0.35
				sfx_death(voices)
				if gs.lives <= 0 {
					gs.state = state_gameover
				} else {
					// Drop any active timed effects between attempts.
					gs.paddle_w = base_paddle_w
					if gs.paddle_x > f32(win_w) - gs.paddle_w {
						gs.paddle_x = f32(win_w) - gs.paddle_w
					}
					gs.expand_timer = 0.0
					gs.slow_timer = 0.0
					slow_active = false
					reset_powerups(powerups)
					reset_balls(balls, gs.paddle_x, gs.paddle_w, base_speed)
				}
			}
		}

		// Damping
		if gs.shake > 0.0 {
			gs.shake = gs.shake - dt * 28.0
			if gs.shake < 0.0 {
				gs.shake = 0.0
			}
		}
		if gs.flash > 0.0 {
			gs.flash = gs.flash - dt * 1.8
			if gs.flash < 0.0 {
				gs.flash = 0.0
			}
		}

		update_stars(stars, dt)
		if gs.state == state_play {
			update_particles(particles, dt)
		}

		audio_tick(audio_stream, audio_buf, mix_buf, voices, dt)

		render_frame(ren, gs, alive, stars, particles, powerups, balls)

		context.temp_allocator.reset()
	}

	// TODO: `defer` all this when C backend `defer` works
	if audio_stream != nil {
		SDL_DestroyAudioStream(audio_stream)
	}
	free(audio_buf)
	free(event_buf)

	alive.free()
	particles.free()
	stars.free()
	powerups.free()
	mix_buf.free()
	voices.free()
	balls.free()
	frame_arena.free()

	SDL_DestroyRenderer(ren)
	SDL_DestroyWindow(win)
	SDL_Quit()
}
