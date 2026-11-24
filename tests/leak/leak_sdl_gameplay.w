$import mem

libsdl :: $library './libSDL3.so'
libc :: $system_library 'libc'

$c libsdl {
	#include <SDL3/SDL.h>
	$flag .ld -lSDL3
}

@[foreign: libsdl; typedef]
struct SDL_Window {}

@[foreign: libsdl; typedef]
struct SDL_Renderer {}

@[foreign: libsdl; typedef]
struct SDL_FRect {
	x f32
	y f32
	w f32
	h f32
}

init_video :: u32(1 << 5)

fn SDL_Init(flags u32) bool $foreign libsdl
fn SDL_CreateWindowAndRenderer(title &char, w int, h int, flags u64, win &&SDL_Window, ren &&SDL_Renderer) bool $foreign libsdl
fn SDL_SetRenderDrawColor(ren &SDL_Renderer, r u8, g u8, b u8, a u8) bool $foreign libsdl
fn SDL_RenderClear(ren &SDL_Renderer) bool $foreign libsdl
fn SDL_RenderFillRect(ren &SDL_Renderer, rect &SDL_FRect) bool $foreign libsdl
fn SDL_RenderDebugText(ren &SDL_Renderer, x f32, y f32, str &char) bool $foreign libsdl
fn SDL_RenderPresent(ren &SDL_Renderer) bool $foreign libsdl
fn SDL_GetTicks() u64 $foreign libsdl
fn SDL_GetMouseState(x &f32, y &f32) int $foreign libsdl

fn rand() int $foreign libc
fn srand(seed u32) $foreign libc

pi :: f32(3.1415927)
twopi :: f32(6.2831853)
halfpi :: f32(1.5707963)

fn iabs(x int) int {
	if x < 0 {
		return -x
	}
	return x
}

fn frand() f32 {
	return f32(iabs(rand()) % 100000) / 100000.0
}

fn fsigned() f32 {
	return frand() * 2.0 - 1.0
}

fn sinf_approx(x f32) f32 {
	v := x
	for v > pi {
		v = v - twopi
	}
	for v < -pi {
		v = v + twopi
	}
	x2 :: v * v
	return v * (1.0 - x2 * (0.16666667 - x2 * (0.00833333 - x2 * 0.00019841)))
}

fn cosf_approx(x f32) f32 {
	return sinf_approx(x + halfpi)
}

fn int_to_str(n int, width int) string {
	v := n
	w := width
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

max_particles :: 240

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

fn spawn_particle(particles &[]Particle, x f32, y f32, vx f32, vy f32, life f32, size f32, cr u8, cg u8, cb u8) {
	idx :: dead_slot(particles)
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

fn spawn_brick_particles(particles &[]Particle, x f32, y f32, cr u8, cg u8, cb u8) {
	for i := 0; i < 16; i++ {
		ang := fsigned() * pi
		spd :: 70.0 + frand() * 220.0
		vx := sinf_approx(ang) * spd
		vy := cosf_approx(ang) * spd - 40.0
		life := 0.45 + frand() * 0.5
		size := 2.0 + frand() * 2.5
		spawn_particle(particles, x, y, vx, vy, life, size, cr, cg, cb)
	}
}

fn update_particles(particles &[]Particle, dt f32) {
	for i := 0; i < particles.len; i++ {
		if particles[i].life > 0.0 {
			particles[i].vy = particles[i].vy + 240.0 * dt
			particles[i].x = particles[i].x + particles[i].vx * dt
			particles[i].y = particles[i].y + particles[i].vy * dt
			particles[i].life = particles[i].life - dt
		}
	}
}

fn draw_solid(ren &SDL_Renderer, x f32, y f32, w f32, h f32, r u8, g u8, b u8) {
	SDL_SetRenderDrawColor(ren, r, g, b, 255)
	rect := SDL_FRect{
		x: x
		y: y
		w: w
		h: h
	}
	SDL_RenderFillRect(ren, &rect)
}

fn draw_particles(ren &SDL_Renderer, particles []Particle) {
	for i := 0; i < particles.len; i++ {
		if particles[i].life > 0.0 {
			draw_solid(ren, particles[i].x, particles[i].y, particles[i].size, particles[i].size, particles[i].cr, particles[i].cg, particles[i].cb)
		}
	}
}

fn main() {
	if !SDL_Init(init_video) {
		panic('SDL_Init failed')
	}
	win :&SDL_Window: nil
	ren :&SDL_Renderer: nil
	if !SDL_CreateWindowAndRenderer(c'leak gameplay', 800, 600, 0, &win, &ren) {
		panic('SDL_CreateWindowAndRenderer failed')
	}
	srand(1)

	frame_arena := mem.make_arena(cap: 64 * 1024)
	context.temp_allocator = frame_arena.allocator()

	particles := []Particle{}
	for i := 0; i < max_particles; i++ {
		particles << Particle{}
	}

	dt :: f32(0.016)
	start := SDL_GetTicks()
	n := 0
	for {
		$if @d.auto_quit {
			if f32(SDL_GetTicks() - start) >= f32(@d.auto_quit) * 1000.0 {
				break
			}
		} $else {
			// avoid running for ever
			if f32(SDL_GetTicks() - start) >= 0.1 * 1000.0 {
				println('@d.auto_quit not sat. This W program is especially designed for catching leak regressions.\nUse -d auto_quit=X to control for how long this should run')
				break
			}
		}
		mx := f32(0)
		my := f32(0)
		SDL_GetMouseState(&mx, &my)
		px :: mx
		py :: my
		sum := f32(0)
		for k := 0; k < 400; k++ {
			sum = sum + px + py + f32(k) + mx - my
		}
		if sum > 1.0e30 {
			n = n + 1
		}

		spawn_brick_particles(&particles, frand() * 800.0, frand() * 600.0, 200, 100, 90)
		update_particles(&particles, dt)

		SDL_SetRenderDrawColor(ren, 10, 12, 30, 255)
		SDL_RenderClear(ren)
		draw_particles(ren, particles)
		score :: int_to_str(n, 7)
		SDL_SetRenderDrawColor(ren, 255, 255, 255, 255)
		SDL_RenderDebugText(ren, 10.0, 10.0, score.str)
		SDL_RenderPresent(ren)

		frame_arena.reset()
		n = n + 1
	}
	frame_arena.free()
}
