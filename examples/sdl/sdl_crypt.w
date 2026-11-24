// CRYPT OF W
//
// First person dungeon crawler written in W
//
// Dungeon is generated at compile time.
//
// Collect all gems and reach the exit portal before ghosts gets you!
//
// Controls:
//   W/S or UP/DOWN    : walk
//   A/D               : strafe
//   LEFT/RIGHT, MOUSE : turn
//   SHIFT             : run
//   M                 : toggle minimap
//   SPACE / ENTER     : start / restart
//   ESC               : quit
//
// Run (C backend is recommended for best frame rates):
//   wlang -b c run crypt.w
//   wlang -b c -d seed=7 run crypt.w       // seed dungeon generator
//   wlang -b c -d auto_quit=5 run crypt.w  // exit after N seconds
//   wlang -b vm run crypt.w                // bytecode VM can run it but it is very slow currently
$import math
$import sdl
$import os.input

scr_w :: 320
scr_h :: 200
half_h :: 100
win_scale :: 3
tex_sz :: 64
tex_px :: 4096
lvl_n :: 25
lvl_cells :: 625
max_gems :: 10
sample_rate :: 22050

// Texture slots
t_floor :: 4
t_ceil :: 5
t_gem :: 6
t_ghost :: 7
t_portal :: 8
tex_count :: 9

// Cell codes, `1`..`4` are walls (texture `code - 1`)
c_gem :: u8(8)
c_exit :: u8(9)
c_ghost :: u8(10)

// Game states
s_title :: 0
s_play :: 1
s_won :: 2
s_over :: 3

fn to_int(n int) int {
	return n
}

seed_wanted :: $if @d.seed { @d.seed } $else { 1337 }
seed :: $run to_int(seed_wanted)

shot_wanted :: $if @d.shot { @d.shot } $else { 0 }
shot_frames :: $run to_int(shot_wanted)

// Dungeon generator

fn rng_next(s u32) u32 {
	x := s ^ (s << 13)
	x = x ^ (x >> 17)
	return x ^ (x << 5)
}

fn rng_pick(s u32, n int) int {
	return int((s >> 8) % u32(n))
}

fn is_wall(v u8) bool {
	return v >= 1 && v <= 4
}

fn gen_level(sd int) [625]u8 {
	n := lvl_n
	m := [625]u8{}
	for i := 0; i < lvl_cells; i++ {
		m[i] = 1
	}
	s := u32(sd) * u32(2654435761) + u32(0x9E3779B9)
	if s == 0 {
		s = 1
	}
	stack := [625]int{}
	sp := 1
	stack[0] = n + 1
	m[n + 1] = 0
	steps :: [4]int{1, -1, n, -n}
	for sp > 0 {
		cur :: stack[sp - 1]
		cx :: cur % n
		cy :: cur / n
		opts := [4]int{}
		no := 0
		if cx + 2 < n - 1 && m[cur + 2] == 1 {
			opts[no] = 0
			no++
		}
		if cx - 2 > 0 && m[cur - 2] == 1 {
			opts[no] = 1
			no++
		}
		if cy + 2 < n - 1 && m[cur + 2 * n] == 1 {
			opts[no] = 2
			no++
		}
		if cy - 2 > 0 && m[cur - 2 * n] == 1 {
			opts[no] = 3
			no++
		}
		if no == 0 {
			sp--
		} else {
			s = rng_next(s)
			st :: steps[opts[rng_pick(s, no)]]
			m[cur + st] = 0
			m[cur + 2 * st] = 0
			stack[sp] = cur + 2 * st
			sp++
		}
	}

	dist := [625]int{}
	for i := 0; i < lvl_cells; i++ {
		dist[i] = -1
	}
	queue := [625]int{}
	qh := 0
	qt := 1
	queue[0] = n + 1
	dist[n + 1] = 0
	far := n + 1
	for qh < qt {
		c := queue[qh]
		qh++
		if dist[c] > dist[far] {
			far = c
		}
		for k := 0; k < 4; k++ {
			nc :: c + steps[k]
			if m[nc] == 0 && dist[nc] < 0 {
				dist[nc] = dist[c] + 1
				queue[qt] = nc
				qt++
			}
		}
	}
	m[far] = c_exit

	gems := 0
	for gems < max_gems {
		best := -1
		for c := 0; c < lvl_cells; c++ {
			if m[c] == 0 && c != n + 1 && dist[c] > 4 {
				walls := 0
				for k := 0; k < 4; k++ {
					if m[c + steps[k]] == 1 {
						walls++
					}
				}
				if walls == 3 && (best < 0 || dist[c] > dist[best]) {
					best = c
				}
			}
		}
		if best < 0 {
			break
		}
		m[best] = c_gem
		gems++
	}

	maxd :: dist[far]
	for gi := 1; gi <= 3; gi++ {
		want := maxd * (gi + 1) / 5
		best := -1
		for c := 0; c < lvl_cells; c++ {
			if m[c] == 0 && dist[c] > 10 && (best < 0 || iabs(dist[c] - want) < iabs(dist[best] - want)) {
				best = c
			}
		}
		if best >= 0 {
			m[best] = c_ghost
		}
	}

	for y := 1; y < n - 1; y++ {
		for x := 1; x < n - 1; x++ {
			c := y * n + x
			if m[c] == 1 {
				h :: !is_wall(m[c - 1]) && !is_wall(m[c + 1]) && is_wall(m[c - n]) && is_wall(m[c + n])
				v :: !is_wall(m[c - n]) && !is_wall(m[c + n]) && is_wall(m[c - 1]) && is_wall(m[c + 1])
				if h || v {
					s = rng_next(s)
					if rng_pick(s, 100) < 11 {
						m[c] = 0
					}
				}
			}
		}
	}

	for c := 0; c < lvl_cells; c++ {
		if m[c] == 1 {
			x :: c % n
			y :: c / n
			s = rng_next(s)
			if rng_pick(s, 100) < 6 {
				m[c] = 4
			} else {
				region := ((x / 8) * 7 + (y / 8) * 3) % 3
				m[c] = u8(1 + region)
			}
		}
	}
	return m
}

$println('[compile time] generating the crypt dungeon (seed ${seed})...')

level :: $run gen_level(seed)

fn iabs(x int) int {
	return if x < 0 { -x } else { x }
}

fn fabs(x f32) f32 {
	return if x < 0 { -x } else { x }
}

fn fsin(x f32) f32 {
	return f32(math.sin(f64(x)))
}

fn fcos(x f32) f32 {
	return f32(math.cos(f64(x)))
}

fn fsqrt(x f32) f32 {
	return f32(math.sqrt(f64(x)))
}

fn fmin(a f32, b f32) f32 {
	return if a < b { a } else { b }
}

// fatan2 returns an approximation of `atan2(y, x)` in radians.
fn fatan2(y f32, x f32) f32 {
	ax :: fabs(x)
	ay := fabs(y)
	if ax < 1e-6 && ay < 1e-6 {
		return 0
	}
	a := if ax > ay { ay / ax } else { ax / ay }
	r := a * (0.7853982 + 0.273 * (1 - a))
	if ay > ax {
		r = 1.5707963 - r
	}
	if x < 0 {
		r = 3.1415927 - r
	}
	return if y < 0 { -r } else { r }
}

fn clampi(x int, lo int, hi int) int {
	if x < lo {
		return lo
	}
	if x > hi {
		return hi
	}
	return x
}

fn hash2(x int, y int, s int) u32 {
	h := u32(x) * u32(374761393) + u32(y) * u32(668265263) + u32(s) * u32(2246822519)
	h = (h ^ (h >> 13)) * u32(1274126177)
	return h ^ (h >> 16)
}

fn vnoise(x int, y int, cell int, s int) int {
	per := tex_sz / cell
	gx :: x / cell
	gy :: y / cell
	fx :: x % cell
	fy :: y % cell
	a := int(hash2(gx % per, gy % per, s) & 255)
	b :: int(hash2((gx + 1) % per, gy % per, s) & 255)
	c := int(hash2(gx % per, (gy + 1) % per, s) & 255)
	d :: int(hash2((gx + 1) % per, (gy + 1) % per, s) & 255)
	top := a + (b - a) * fx / cell
	bot :: c + (d - c) * fx / cell
	return top + (bot - top) * fy / cell
}

fn rgb(r int, g int, b int) u32 {
	return u32(0xff000000) | (u32(clampi(r, 0, 255)) << 16) | (u32(clampi(g, 0, 255)) << 8) | u32(clampi(b, 0, 255))
}

fn shade(c u32, f int) u32 {
	r := int((c >> 16) & 255) * f >> 8
	g := int((c >> 8) & 255) * f >> 8
	b :: int(c & 255) * f >> 8
	fog := (256 - clampi(f, 0, 256)) >> 5
	return rgb(r, g, b + fog)
}

fn blend(dst u32, src u32, a int) u32 {
	r := (int((dst >> 16) & 255) * (256 - a) + int((src >> 16) & 255) * a) >> 8
	g := (int((dst >> 8) & 255) * (256 - a) + int((src >> 8) & 255) * a) >> 8
	b := (int(dst & 255) * (256 - a) + int(src & 255) * a) >> 8
	return rgb(r, g, b)
}

// seg_dist returns the distance from point `(px, py)` to the segment `(ax, ay)`-`(bx, by)`.
fn seg_dist(px f32, py f32, ax f32, ay f32, bx f32, by f32) f32 {
	dx :: bx - ax
	dy := by - ay
	t := ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy)
	if t < 0 {
		t = 0
	}
	if t > 1 {
		t = 1
	}
	ex :: px - (ax + dx * t)
	ey := py - (ay + dy * t)
	return fsqrt(ex * ex + ey * ey)
}

fn w_glyph_dist(x f32, y f32) f32 {
	d := seg_dist(x, y, 10, 14, 21, 50)
	d = fmin(d, seg_dist(x, y, 21, 50, 32, 26))
	d = fmin(d, seg_dist(x, y, 32, 26, 43, 50))
	return fmin(d, seg_dist(x, y, 43, 50, 54, 14))
}

fn gen_textures(tex &[]u32) {
	for y := 0; y < tex_sz; y++ {
		for x := 0; x < tex_sz; x++ {
			i :: y * tex_sz + x
			grain :: int(hash2(x, y, 7) & 31) - 16
			n1 :: vnoise(x, y, 8, 3)
			n2 :: vnoise(x, y, 16, 11)

			// 0: red brick
			row := y / 16
			bx :: (x + (row % 2) * 16) % 32
			by :: y % 16
			brick_id :: int(hash2((x + (row % 2) * 16) / 32, row, 5) & 63)
			if bx < 2 || by < 2 {
				m := 60 + n1 / 8 + grain / 2
				tex[i] = rgb(m, m - 4, m - 10)
			} else {
				br := 140 + brick_id + n1 / 6 + grain
				tex[i] = rgb(br, br * 45 / 100, br * 32 / 100)
			}

			// 1: grey stone blocks
			brow := y / 32
			sx := (x + (brow % 2) * 21) % 32
			sy := y % 32
			stone := 105 + n2 / 5 + grain + int(hash2((x + (brow % 2) * 21) / 32, brow, 9) & 31)
			crack :: iabs(vnoise(x, y, 4, 21) - 128) < 6
			if sx < 2 || sy < 2 {
				stone = 45 + grain / 2
			} else if crack {
				stone = stone - 45
			}
			tex[tex_px + i] = rgb(stone * 92 / 100, stone * 95 / 100, stone)

			// 2: mossy stone
			moss :: vnoise(x, y, 8, 31) + vnoise(x, y, 4, 37) / 3
			if moss > 190 && sx >= 2 && sy >= 2 {
				gm := 70 + (moss - 190) + grain
				tex[2 * tex_px + i] = rgb(gm * 45 / 100, gm, gm * 30 / 100)
			} else {
				tex[2 * tex_px + i] = rgb(stone * 80 / 100, stone * 90 / 100, stone * 75 / 100)
			}

			// 3: obsidian rune stone
			wd := w_glyph_dist(f32(x), f32(y))
			dark := 30 + n1 / 10 + grain / 2
			if wd < 3.2 {
				g := int(255 - wd * 30)
				tex[3 * tex_px + i] = (rgb(g * 70 / 100, g * 35 / 100, g) & u32(0x00ffffff)) | u32(0xfe000000)
			} else if wd < 7 {
				halo := int((7 - wd) * 12)
				tex[3 * tex_px + i] = rgb(dark + halo, dark, dark + halo * 2)
			} else {
				tex[3 * tex_px + i] = rgb(dark, dark - 4, dark + 8)
			}

			// 4: floor
			fsx :: x % 32
			fsy :: y % 32
			flag := 95 + n2 / 6 + grain + int(hash2(x / 32, y / 32, 13) & 31)
			if fsx < 2 || fsy < 2 {
				flag = 35
			}
			tex[t_floor * tex_px + i] = rgb(flag, flag * 82 / 100, flag * 62 / 100)

			// 5: ceiling
			plank := 70 + vnoise(x, y * 8 % 64, 8, 41) / 6 + grain / 2
			if x % 16 == 0 {
				plank = 25
			}
			if y < 6 {
				plank = 40 + grain / 2
			}
			tex[t_ceil * tex_px + i] = rgb(plank, plank * 70 / 100, plank * 45 / 100)

			// 6: gem (alpha 0 = transparent)
			dx :: fabs(f32(x) - 31.5)
			dy := f32(y) - 34
			shape :: dx / 16 + fabs(dy) / (if dy < 0 { f32(12) } else { f32(24) })
			if shape <= 1 {
				facet := if dy < 0 { 60 } else { 0 }
				facet += if f32(x) < 31.5 { 50 } else { 0 }
				edge :: if shape > 0.82 { 70 } else { 0 }
				gl := 120 + facet + edge + n1 / 8
				tex[t_gem * tex_px + i] = rgb(gl * 40 / 100, gl, gl * 90 / 100)
			} else {
				tex[t_gem * tex_px + i] = 0
			}

			// 7: ghost
			gx := f32(x) - 31.5
			gy :: f32(y) - 24
			head :: gx * gx + gy * gy < 20 * 20
			hem :: 54 + 5 * fsin(f32(x) * 0.55)
			body :: fabs(gx) < 20 && y >= 24 && f32(y) < hem
			if head || body {
				ex1 :: (f32(x) - 23) * (f32(x) - 23) / 16 + (f32(y) - 24) * (f32(y) - 24) / 36
				ex2 :: (f32(x) - 40) * (f32(x) - 40) / 16 + (f32(y) - 24) * (f32(y) - 24) / 36
				mouth :: (f32(x) - 31.5) * (f32(x) - 31.5) / 30 + (f32(y) - 38) * (f32(y) - 38) / 12
				if ex1 < 1 || ex2 < 1 {
					tex[t_ghost * tex_px + i] = rgb(20, 0, 10)
				} else if mouth < 1 {
					tex[t_ghost * tex_px + i] = rgb(60, 0, 20)
				} else {
					lum := 200 - int(fabs(gx) * 3) + n1 / 10
					tex[t_ghost * tex_px + i] = rgb(lum * 85 / 100, lum, lum)
				}
			} else {
				tex[t_ghost * tex_px + i] = 0
			}

			// 8: portal
			px := f32(x) - 31.5
			py := f32(y) - 31.5
			r := fsqrt(px * px + py * py)
			if r < 30 {
				ang :: fatan2(py, px)
				swirl := fsin(ang * 5 + r * 0.35) * 0.5 + 0.5
				ring := 1 - fabs(r - 22) / 8
				if ring < 0 {
					ring = 0
				}
				core :: if r < 15 { (15 - r) / 15 } else { f32(0) }
				v :: ring * (0.55 + 0.45 * swirl) + core * 0.6
				if v < 0.08 {
					tex[t_portal * tex_px + i] = 0
				} else {
					c := int(v * 255)
					tex[t_portal * tex_px + i] = rgb(c * 75 / 100 + 30, c * 30 / 100, c)
				}
			} else {
				tex[t_portal * tex_px + i] = 0
			}
		}
	}
}

struct Ghost {
	x     f32
	y     f32
	tx    f32
	ty    f32
	home  int
	last  int
	phase f32
}

struct Gem {
	x     f32
	y     f32
	taken bool
}

struct Sprite {
	kind int
	idx  int
	dist f32
}

struct Game {
	cells    [625]u8
	seen     [625]u8
	flow     [625]int
	flow_at  int
	px       f32
	py       f32
	pa       f32
	start_a  f32
	gems     []Gem
	ghosts   []Ghost
	sprites  []Sprite
	exit_x   f32
	exit_y   f32
	got      int
	lives    int
	state    int
	t        f32
	play_t   f32
	hurt     f32
	danger   f32
	open_t   f32
	minimap  bool
	rng      u32
	fb       []u32
	tex      []u32
	zbuf     []f32
	cone     []int
	audio    &sdl.AudioStream
	abuf     []i16
	out_w    f32 // render output width in pixels
	out_h    f32 // render output height in pixels
	ui_scale f32 // HUD scale of the render output, 1.0 at the window size the HUD is laid out for
	view_w   f32 // HUD width at the current render scale
	view_h   f32 // HUD height at the current render scale
}

fn (g &Game) solid_at(x int, y int) bool {
	if x < 0 || y < 0 || x >= lvl_n || y >= lvl_n {
		return true
	}
	return is_wall(g.cells[y * lvl_n + x])
}

fn (g &Game) reset() {
	lv :: level
	g.gems.clear()
	g.ghosts.clear()
	for c := 0; c < lvl_cells; c++ {
		v := lv[c]
		x :: f32(c % lvl_n) + 0.5
		y :: f32(c / lvl_n) + 0.5
		if v == c_gem {
			g.gems << Gem{
				x: x
				y: y
			}
			v = 0
		} else if v == c_exit {
			g.exit_x = x
			g.exit_y = y
			v = 0
		} else if v == c_ghost {
			g.ghosts << Ghost{
				x:     x
				y:     y
				tx:    x
				ty:    y
				home:  c
				last:  -1
				phase: f32(c)
			}
			v = 0
		}
		g.cells[c] = v
		g.seen[c] = 0
	}
	g.px = 1.5
	g.py = 1.5

	g.pa = if g.solid_at(2, 1) { f32(1.5707963) } else { f32(0) }
	g.start_a = g.pa
	g.got = 0
	g.lives = 3
	g.play_t = 0
	g.hurt = 0
	g.open_t = 0
	g.flow_at = -1
}

fn (g &Game) respawn() {
	g.px = 1.5
	g.py = 1.5
	g.pa = g.start_a
	for i := 0; i < g.ghosts.len; i++ {
		gh := g.ghosts[i]
		gh.x = f32(gh.home % lvl_n) + 0.5
		gh.y = f32(gh.home / lvl_n) + 0.5
		gh.tx = gh.x
		gh.ty = gh.y
		gh.last = -1
		g.ghosts[i] = gh
	}
	g.flow_at = -1
}

fn (g &Game) update_flow() {
	pc :: int(g.py) * lvl_n + int(g.px)
	if pc == g.flow_at {
		return
	}
	g.flow_at = pc
	for i := 0; i < lvl_cells; i++ {
		g.flow[i] = -1
	}
	queue := [625]int{}
	qh := 0
	qt := 1
	queue[0] = pc
	g.flow[pc] = 0
	steps :: [4]int{1, -1, lvl_n, -lvl_n}
	for qh < qt {
		c :: queue[qh]
		qh++
		for k := 0; k < 4; k++ {
			nc := c + steps[k]
			if nc >= 0 && nc < lvl_cells && !is_wall(g.cells[nc]) && g.flow[nc] < 0 {
				g.flow[nc] = g.flow[c] + 1
				queue[qt] = nc
				qt++
			}
		}
	}
}

fn (g &Game) rand(n int) int {
	g.rng = rng_next(g.rng)
	return rng_pick(g.rng, n)
}

fn (g &Game) ghost_next(gh Ghost) Ghost {
	r := gh
	c :: int(r.y) * lvl_n + int(r.x)
	steps :: [4]int{1, -1, lvl_n, -lvl_n}
	best := -1
	hunt :: g.flow[c] >= 0 && g.flow[c] <= 9 + g.got
	if hunt && g.rand(100) < 90 {
		for k := 0; k < 4; k++ {
			nc := c + steps[k]
			if !is_wall(g.cells[nc]) && g.flow[nc] >= 0 && (best < 0 || g.flow[nc] < g.flow[best]) {
				best = nc
			}
		}
	} else {
		opts := [4]int{}
		no := 0
		for k := 0; k < 4; k++ {
			nc := c + steps[k]
			if !is_wall(g.cells[nc]) && nc != r.last {
				opts[no] = nc
				no++
			}
		}
		if no > 0 {
			best = opts[g.rand(no)]
		} else {
			best = r.last
		}
	}
	if best >= 0 {
		r.last = c
		r.tx = f32(best % lvl_n) + 0.5
		r.ty = f32(best / lvl_n) + 0.5
	}
	return r
}

fn (g &Game) try_move(dx f32, dy f32) {
	rad := f32(0.22)
	nx :: g.px + dx
	ox := if dx > 0 { rad } else { -rad }
	if !g.solid_at(int(nx + ox), int(g.py - rad)) && !g.solid_at(int(nx + ox), int(g.py + rad)) {
		g.px = nx
	}
	ny :: g.py + dy
	oy := if dy > 0 { rad } else { -rad }
	if !g.solid_at(int(g.px - rad), int(ny + oy)) && !g.solid_at(int(g.px + rad), int(ny + oy)) {
		g.py = ny
	}
}

sfx_gem :: 0
sfx_open :: 1
sfx_hurt :: 2
sfx_win :: 3
sfx_start :: 4

fn tone(buf &[]i16, at int, secs f32, f0 f32, f1 f32, vol f32, noise bool) int {
	n := int(secs * f32(sample_rate))
	phase := f32(0)
	for i := 0; i < n; i++ {
		if at + i >= buf.len {
			return buf.len
		}
		k := f32(i) / f32(n)
		f :: f0 + (f1 - f0) * k
		phase += f / f32(sample_rate)
		phase -= f32(int(phase))
		v := if phase < 0.5 { f32(1) } else { f32(-1) }
		if noise {
			v = f32(int(hash2(i, int(phase * 16), 3) & 255) - 128) / 128
		}
		env := (1 - k) * (1 - k)
		if i < 40 {
			env *= f32(i) / 40
		}
		buf[at + i] = i16(int(v * env * vol * 9000))
	}
	return at + n
}

fn (g &Game) sfx(kind int) {
	if g.audio == nil {
		return
	}
	n := 0
	if kind == sfx_gem {
		n = tone(&g.abuf, 0, 0.06, 988, 988, 1, false)
		n = tone(&g.abuf, n, 0.16, 1480, 1470, 1, false)
	} else if kind == sfx_open {
		n = tone(&g.abuf, 0, 0.9, 110, 880, 1, false)
	} else if kind == sfx_hurt {
		n = tone(&g.abuf, 0, 0.45, 300, 40, 1.4, true)
	} else if kind == sfx_win {
		n = tone(&g.abuf, 0, 0.12, 523, 523, 1, false)
		n = tone(&g.abuf, n, 0.12, 659, 659, 1, false)
		n = tone(&g.abuf, n, 0.12, 784, 784, 1, false)
		n = tone(&g.abuf, n, 0.5, 1046, 1040, 1, false)
	} else if kind == sfx_start {
		n = tone(&g.abuf, 0, 0.25, 220, 110, 1, false)
		n = tone(&g.abuf, n, 0.35, 147, 73, 1, false)
	}
	sdl.clear_audio_stream(g.audio)
	sdl.put_audio_stream_data(g.audio, g.abuf.data, n * 2)
}

fn (g &Game) light(d f32) int {
	flicker :: 0.94 + 0.06 * fsin(g.t * 13) * fsin(g.t * 7.3)
	f := int(330 * flicker / (1 + 0.16 * d * d))
	return clampi(f, 0, 256)
}

fn (g &Game) render() {
	fb := &u32(g.fb.data)
	tex :: &u32(g.tex.data)
	dirx :: fcos(g.pa)
	diry :: fsin(g.pa)
	planex :: -diry * 0.66
	planey := dirx * 0.66
	portal_open := g.got == g.gems.len

	// floor and ceiling
	rdx0 := dirx - planex
	rdy0 := diry - planey
	rdx1 :: dirx + planex
	rdy1 :: diry + planey
	exit_cell :: int(g.exit_y) * lvl_n + int(g.exit_x)
	for x := 0; x < scr_w; x++ {
		fb[(half_h - 1) * scr_w + x] = 0xff000000
		fb[half_h * scr_w + x] = 0xff000000
	}
	for y := half_h + 1; y < scr_h; y++ {
		row_dist := f32(half_h) / f32(y - half_h)
		stepx :: row_dist * (rdx1 - rdx0) / f32(scr_w)
		stepy :: row_dist * (rdy1 - rdy0) / f32(scr_w)
		fx := g.px + row_dist * rdx0
		fy := g.py + row_dist * rdy0
		lf :: g.light(row_dist)
		frow :: y * scr_w
		crow :: (scr_h - y - 1) * scr_w
		for x := 0; x < scr_w; x++ {
			cx := int(fx)
			cy := int(fy)
			tx := int(f32(tex_sz) * (fx - f32(cx))) & 63
			ty :: int(f32(tex_sz) * (fy - f32(cy))) & 63
			fx += stepx
			fy += stepy
			f := (lf * g.cone[x]) >> 8
			ti :: ty * tex_sz + tx
			fc := shade(tex[t_floor * tex_px + ti], f)
			if portal_open && cy * lvl_n + cx == exit_cell {
				fc = blend(fc, rgb(200, 60, 255), 110)
			}
			fb[frow + x] = fc
			fb[crow + x] = shade(tex[t_ceil * tex_px + ti], f * 3 / 4)
		}
	}

	// walls
	for x := 0; x < scr_w; x++ {
		camx :: 2 * f32(x) / f32(scr_w) - 1
		rdx := dirx + planex * camx
		rdy := diry + planey * camx
		mx := int(g.px)
		my := int(g.py)
		ddx :: if rdx == 0 { f32(1e30) } else { fabs(1 / rdx) }
		ddy :: if rdy == 0 { f32(1e30) } else { fabs(1 / rdy) }
		sdx := f32(0)
		sdy := f32(0)
		stx := 1
		sty := 1
		if rdx < 0 {
			stx = -1
			sdx = (g.px - f32(mx)) * ddx
		} else {
			sdx = (f32(mx) + 1 - g.px) * ddx
		}
		if rdy < 0 {
			sty = -1
			sdy = (g.py - f32(my)) * ddy
		} else {
			sdy = (f32(my) + 1 - g.py) * ddy
		}
		side := 0
		for i := 0; i < 64; i++ {
			if sdx < sdy {
				sdx += ddx
				mx += stx
				side = 0
			} else {
				sdy += ddy
				my += sty
				side = 1
			}
			if g.solid_at(mx, my) {
				break
			}
		}
		perp := if side == 0 { sdx - ddx } else { sdy - ddy }
		if perp < 0.01 {
			perp = 0.01
		}
		g.zbuf[x] = perp
		lh := int(f32(scr_h) / perp)
		ds :: clampi(half_h - lh / 2, 0, scr_h - 1)
		de :: clampi(half_h + lh / 2, 0, scr_h - 1)
		wallx := if side == 0 { g.py + perp * rdy } else { g.px + perp * rdx }
		wallx -= f32(int(wallx))
		tx := int(wallx * f32(tex_sz)) & 63
		if (side == 0 && rdx > 0) || (side == 1 && rdy < 0) {
			tx = 63 - tx
		}
		code := 2
		if mx >= 0 && my >= 0 && mx < lvl_n && my < lvl_n {
			code = int(g.cells[my * lvl_n + mx])
		}
		toff := (code - 1) * tex_px
		f := (g.light(perp) * g.cone[x]) >> 8
		if side == 1 {
			f = f * 3 / 4
		}
		glow :: 170 + int(80 * fsin(g.t * 3 + f32(mx + my)))
		step :: f32(tex_sz) / f32(lh)
		tpos := (f32(ds - half_h) + f32(lh) / 2) * step
		for y := ds; y <= de; y++ {
			c := tex[toff + (int(tpos) & 63) * tex_sz + tx]
			tpos += step
			if (c >> 24) == 0xfe {
				fb[y * scr_w + x] = shade(c, if f > glow { f } else { glow })
			} else {
				fb[y * scr_w + x] = shade(c, f)
			}
		}
	}

	g.sprites.clear()
	for i := 0; i < g.gems.len; i++ {
		if !g.gems[i].taken {
			dx := g.gems[i].x - g.px
			dy := g.gems[i].y - g.py
			g.sprites << Sprite{
				kind: t_gem
				idx:  i
				dist: dx * dx + dy * dy
			}
		}
	}
	for i := 0; i < g.ghosts.len; i++ {
		dx :: g.ghosts[i].x - g.px
		dy :: g.ghosts[i].y - g.py
		g.sprites << Sprite{
			kind: t_ghost
			idx:  i
			dist: dx * dx + dy * dy
		}
	}
	edx :: g.exit_x - g.px
	edy :: g.exit_y - g.py
	g.sprites << Sprite{
		kind: t_portal
		idx:  0
		dist: edx * edx + edy * edy
	}
	for i := 1; i < g.sprites.len; i++ {
		j := i
		for j > 0 && g.sprites[j - 1].dist < g.sprites[j].dist {
			tmp :: g.sprites[j]
			g.sprites[j] = g.sprites[j - 1]
			g.sprites[j - 1] = tmp
			j--
		}
	}
	inv :: 1 / (planex * diry - dirx * planey)
	for si := 0; si < g.sprites.len; si++ {
		sp :: g.sprites[si]
		sx := f32(0)
		sy := f32(0)
		size := f32(1)
		lift := f32(0)
		if sp.kind == t_gem {
			sx = g.gems[sp.idx].x
			sy = g.gems[sp.idx].y
			size = 0.5
			lift = 0.55 + 0.08 * fsin(g.t * 3 + f32(sp.idx))
		} else if sp.kind == t_ghost {
			sx = g.ghosts[sp.idx].x
			sy = g.ghosts[sp.idx].y
			size = 0.85
			lift = 0.05 + 0.06 * fsin(g.t * 2.2 + g.ghosts[sp.idx].phase)
		} else {
			sx = g.exit_x
			sy = g.exit_y
			size = if portal_open { 0.95 + 0.05 * fsin(g.t * 6) } else { f32(0.6) }
			lift = 0.1
		}
		rx :: sx - g.px
		ry := sy - g.py
		tfx :: inv * (diry * rx - dirx * ry)
		tfy := inv * (-planey * rx + planex * ry)
		if tfy < 0.15 {
			continue
		}
		scx :: int(f32(scr_w) / 2 * (1 + tfx / tfy))
		full :: f32(scr_h) / tfy
		sz := int(full * size)
		if sz < 1 {
			continue
		}
		vmove :: int(full * lift)
		ys := half_h - sz / 2 + vmove
		xs := scx - sz / 2
		f :: g.light(fsqrt(sp.dist))
		toff :: sp.kind * tex_px
		for x := clampi(xs, 0, scr_w); x < clampi(xs + sz, 0, scr_w); x++ {
			if tfy >= g.zbuf[x] {
				continue
			}
			ttx := (x - xs) * tex_sz / sz
			if sp.kind == t_portal && portal_open {
				ttx = (ttx + int(g.t * 40)) & 63
			}
			for y := clampi(ys, 0, scr_h); y < clampi(ys + sz, 0, scr_h); y++ {
				tty :: (y - ys) * tex_sz / sz
				c := tex[toff + (tty & 63) * tex_sz + (ttx & 63)]
				if (c >> 24) == 0 {
					continue
				}
				o := y * scr_w + x
				if sp.kind == t_gem {
					fb[o] = shade(c, clampi(f + 140, 0, 256))
				} else if sp.kind == t_ghost {
					fb[o] = blend(fb[o], shade(c, clampi(f + 60, 0, 256)), 150 + int(50 * fsin(g.t * 5 + f32(y) * 0.2)))
				} else if portal_open {
					fb[o] = blend(fb[o], c, 230)
				} else {
					fb[o] = blend(fb[o], shade(c, 90), 90)
				}
			}
		}
	}

	// danger and hurt
	tint :: g.hurt * 200 + g.danger * 110
	if tint > 4 {
		for y := 0; y < scr_h; y++ {
			ey :: fabs(f32(y - half_h)) / f32(half_h)
			for x := 0; x < scr_w; x++ {
				ex :: fabs(f32(x - scr_w / 2)) / f32(scr_w / 2)
				e :: ex * ex + ey * ey
				a := int(tint * (0.25 + e * 0.75))
				if a > 0 {
					o :: y * scr_w + x
					fb[o] = blend(fb[o], rgb(180, 0, 20), clampi(a, 0, 230))
				}
			}
		}
	}

	if g.minimap {
		g.render_minimap(fb)
	}
}

fn (g &Game) render_minimap(fb &u32) {
	cs := 3
	ox :: scr_w - lvl_n * cs - 4
	oy :: 4
	for c := 0; c < lvl_cells; c++ {
		if g.seen[c] == 0 {
			continue
		}
		col := u32(0)
		a := 170
		if is_wall(g.cells[c]) {
			col = if g.cells[c] == 4 { rgb(170, 80, 255) } else { rgb(120, 95, 70) }
		} else {
			col = rgb(30, 26, 34)
		}
		if c == int(g.exit_y) * lvl_n + int(g.exit_x) {
			col = rgb(200, 60, 255)
			a = 255
		}
		x0 :: ox + (c % lvl_n) * cs
		y0 :: oy + (c / lvl_n) * cs
		for yy := 0; yy < cs; yy++ {
			for xx := 0; xx < cs; xx++ {
				o :: (y0 + yy) * scr_w + x0 + xx
				fb[o] = blend(fb[o], col, a)
			}
		}
	}
	for i := 0; i < g.gems.len; i++ {
		c := int(g.gems[i].y) * lvl_n + int(g.gems[i].x)
		if !g.gems[i].taken && g.seen[c] != 0 {
			fb[(oy + int(g.gems[i].y * f32(cs))) * scr_w + ox + int(g.gems[i].x * f32(cs))] = rgb(80, 255, 220)
		}
	}
	for i := 0; i < g.ghosts.len; i++ {
		c :: int(g.ghosts[i].y) * lvl_n + int(g.ghosts[i].x)
		if g.seen[c] != 0 {
			gx :: ox + int(g.ghosts[i].x * f32(cs))
			gy :: oy + int(g.ghosts[i].y * f32(cs))
			fb[gy * scr_w + gx] = rgb(255, 40, 40)
			fb[gy * scr_w + gx + 1] = rgb(255, 40, 40)
		}
	}
	ppx :: ox + int(g.px * f32(cs))
	ppy :: oy + int(g.py * f32(cs))
	fb[ppy * scr_w + ppx] = rgb(255, 255, 255)
	fb[(ppy + int(fsin(g.pa) * 2.5)) * scr_w + ppx + int(fcos(g.pa) * 2.5)] = rgb(255, 230, 120)
}

fn (g &Game) reveal() {
	cx :: int(g.px)
	cy :: int(g.py)
	for dy := -2; dy <= 2; dy++ {
		for dx := -2; dx <= 2; dx++ {
			x := cx + dx
			y := cy + dy
			if x >= 0 && y >= 0 && x < lvl_n && y < lvl_n {
				g.seen[y * lvl_n + x] = 1
			}
		}
	}
}

fn (g &Game) update(dt f32, inp &input.Input, mouse_dx f32) {
	g.t += dt
	if g.hurt > 0 {
		g.hurt -= dt * 1.5
		if g.hurt < 0 {
			g.hurt = 0
		}
	}
	if g.state != s_play {
		g.pa += dt * 0.25
		return
	}
	g.play_t += dt

	run :: inp.shift_down()
	speed :: if run { f32(3.6) } else { f32(2.2) }
	turn :: f32(2.6)
	if inp.key_down(.key_left) {
		g.pa -= turn * dt
	}
	if inp.key_down(.key_right) {
		g.pa += turn * dt
	}
	g.pa += mouse_dx * 0.0035
	dirx :: fcos(g.pa)
	diry :: fsin(g.pa)
	mvx := f32(0)
	mvy := f32(0)
	if inp.key_down(.key_w) || inp.key_down(.key_up) {
		mvx += dirx
		mvy += diry
	}
	if inp.key_down(.key_s) || inp.key_down(.key_down) {
		mvx -= dirx
		mvy -= diry
	}
	if inp.key_down(.key_a) {
		mvx += diry
		mvy -= dirx
	}
	if inp.key_down(.key_d) {
		mvx -= diry
		mvy += dirx
	}
	ml :: fsqrt(mvx * mvx + mvy * mvy)
	if ml > 0.01 {
		g.try_move(mvx / ml * speed * dt, mvy / ml * speed * dt)
	}
	g.reveal()

	for i := 0; i < g.gems.len; i++ {
		gm := g.gems[i]
		if !gm.taken {
			dx := gm.x - g.px
			dy := gm.y - g.py
			if dx * dx + dy * dy < 0.3 {
				gm.taken = true
				g.gems[i] = gm
				g.got++
				if g.got == g.gems.len {
					g.open_t = 3
					g.sfx(sfx_open)
				} else {
					g.sfx(sfx_gem)
				}
			}
		}
	}
	if g.open_t > 0 {
		g.open_t -= dt
	}

	if g.got == g.gems.len {
		dx := g.exit_x - g.px
		dy := g.exit_y - g.py
		if dx * dx + dy * dy < 0.3 {
			g.state = s_won
			g.sfx(sfx_win)
			return
		}
	}

	g.update_flow()
	gspeed :: 1.55 + 0.11 * f32(g.got)
	nearest := f32(99)
	for i := 0; i < g.ghosts.len; i++ {
		gh := g.ghosts[i]
		dx :: gh.tx - gh.x
		dy := gh.ty - gh.y
		d :: fsqrt(dx * dx + dy * dy)
		st :: gspeed * dt
		if d <= st {
			gh.x = gh.tx
			gh.y = gh.ty
			gh = g.ghost_next(gh)
		} else {
			gh.x += dx / d * st
			gh.y += dy / d * st
		}
		g.ghosts[i] = gh
		pdx :: gh.x - g.px
		pdy := gh.y - g.py
		pd :: fsqrt(pdx * pdx + pdy * pdy)
		if pd < nearest {
			nearest = pd
		}
	}
	g.danger = if nearest < 4 { (4 - nearest) / 4 * (0.6 + 0.4 * fsin(g.t * 9)) } else { f32(0) }
	if nearest < 0.45 {
		g.lives--
		g.hurt = 1
		g.sfx(sfx_hurt)
		if g.lives <= 0 {
			g.state = s_over
		} else {
			g.respawn()
		}
	}
}

fn text(ren &sdl.Renderer, x f32, y f32, s string, r u8, gr u8, b u8) {
	sdl.set_render_draw_color(ren, 0, 0, 0, 255)
	sdl.render_debug_text(ren, x + 1, y + 1, s.str)
	sdl.set_render_draw_color(ren, r, gr, b, 255)
	sdl.render_debug_text(ren, x, y, s.str)
}

fn center_text(ren &sdl.Renderer, w f32, y f32, s string, r u8, gr u8, b u8) {
	text(ren, (w - f32(s.len) * 8) / 2, y, s, r, gr, b)
}

fn band(ren &sdl.Renderer, w f32, y f32, h f32, a u8) {
	sdl.set_render_draw_color(ren, 8, 2, 16, a)
	rect := sdl.FRect{
		x: 0
		y: y
		w: w
		h: h
	}
	sdl.render_fill_rect(ren, &rect)
}

// fit_hud fits the HUD to render output size
fn (g &Game) fit_hud(ren &sdl.Renderer) {
	out_w := 0
	out_h := 0
	if !sdl.get_current_render_output_size(ren, &out_w, &out_h) {
		out_w = scr_w * win_scale
		out_h = scr_h * win_scale
	}
	g.out_w = f32(out_w)
	g.out_h = f32(out_h)
	g.ui_scale = fmin(g.out_w / f32(scr_w * win_scale), g.out_h / f32(scr_h * win_scale))
}

// zoom sets the render scale to `z` times HUD scale and `view_w` x `view_h` to HUD size at that scale.
fn (g &Game) zoom(ren &sdl.Renderer, z f32) {
	sdl.set_render_scale(ren, z * g.ui_scale, z * g.ui_scale)
	g.view_w = g.out_w / (z * g.ui_scale)
	g.view_h = g.out_h / (z * g.ui_scale)
}

fn (g &Game) hud(ren &sdl.Renderer) {
	g.fit_hud(ren)
	if g.state == s_title {
		g.zoom(ren, 1)
		band(ren, g.view_w, g.view_h * 0.22, g.view_h * 0.56, 170)
		g.zoom(ren, 5)
		blink := u8(200 + int(55 * fsin(g.t * 2)))
		center_text(ren, g.view_w, g.view_h * 0.3, 'CRYPT OF W', blink, 90, 255)
		g.zoom(ren, 2)
		center_text(ren, g.view_w, g.view_h * 0.5, 'dungeons generated at compile time by W'@temp, 200, 190, 220)
		center_text(ren, g.view_w, g.view_h * 0.5 + 14, 'seed ${seed} - ${g.gems.len} gems - ${g.ghosts.len} ghosts'@temp, 150, 140, 170)
		center_text(ren, g.view_w, g.view_h * 0.5 + 40, 'collect all gems and reach the portal'@temp, 230, 220, 160)
		if int(g.t * 2) % 2 == 0 {
			center_text(ren, g.view_w, g.view_h * 0.5 + 76, 'PRESS SPACE'@temp, 255, 255, 255)
		}
		g.zoom(ren, 1)
		center_text(ren, g.view_w, g.view_h * 0.72, 'WASD / ARROWS move   MOUSE turn   SHIFT run   M map   ESC quit'@temp, 170, 160, 190)
		return
	}
	g.zoom(ren, 2)
	gem_col := if g.got == g.gems.len { u8(255) } else { u8(120) }
	text(ren, 8, 8, 'GEMS ${g.got}/${g.gems.len}'@temp, gem_col, 255, 220)
	text(ren, 8, 20, 'LIVES ${g.lives}'@temp, 255, 110, 110)
	secs :: int(g.play_t)
	text(ren, 8, 32, 'TIME ${secs / 60}:${secs % 60 / 10}${secs % 10}'@temp, 220, 220, 220)
	if g.open_t > 0 && int(g.t * 4) % 2 == 0 {
		center_text(ren, g.view_w, g.view_h * 0.3, 'THE PORTAL IS OPEN!'@temp, 230, 120, 255)
	}
	if g.state == s_won {
		g.zoom(ren, 1)
		band(ren, g.view_w, g.view_h * 0.3, g.view_h * 0.4, 190)
		g.zoom(ren, 4)
		center_text(ren, g.view_w, g.view_h * 0.4, 'ESCAPED!', 120, 255, 200)
		g.zoom(ren, 2)
		center_text(ren, g.view_w, g.view_h * 0.55, 'out of the crypt in ${secs} seconds with ${g.lives} lives left'@temp, 230, 230, 230)
		center_text(ren, g.view_w, g.view_h * 0.62, 'try another dungeon: wlang -b c -d seed=${seed + 1} run crypt.w'@temp, 170, 160, 200)
		center_text(ren, g.view_w, g.view_h * 0.62 + 14, 'SPACE to play again'@temp, 255, 255, 255)
	} else if g.state == s_over {
		g.zoom(ren, 1)
		band(ren, g.view_w, g.view_h * 0.3, g.view_h * 0.4, 190)
		g.zoom(ren, 4)
		center_text(ren, g.view_w, g.view_h * 0.4, 'CONSUMED', 255, 60, 60)
		g.zoom(ren, 2)
		center_text(ren, g.view_w, g.view_h * 0.55, 'the ghosts got you with ${g.got} of ${g.gems.len} gems'@temp, 230, 230, 230)
		center_text(ren, g.view_w, g.view_h * 0.62 + 14, 'SPACE to try again'@temp, 255, 255, 255)
	}
	g.zoom(ren, 1)
}

fn main() {
	if !sdl.init(sdl.init_video | sdl.init_audio) {
		panic('SDL init failed')
	}
	win :&sdl.Window: nil
	ren :&sdl.Renderer: nil
	if !sdl.create_window_and_renderer(c'CRYPT OF W', scr_w * win_scale, scr_h * win_scale, 0, &win, &ren) {
		panic('SDL create_window_and_renderer failed')
	}
	$if @d.auto_quit {
		sdl.set_render_vsync(ren, 0)
	} $else {
		sdl.set_render_vsync(ren, if shot_frames > 0 { 0 } else { 1 })
	}
	sdl.set_render_draw_blend_mode(ren, sdl.blendmode_blend)
	screen := sdl.create_texture(ren, sdl.pixelformat_argb8888, sdl.textureaccess_streaming, scr_w, scr_h)
	sdl.set_texture_scale_mode(screen, sdl.scalemode_nearest)

	spec := sdl.AudioSpec{
		format:   .s16le
		channels: 1
		freq:     sample_rate
	}
	audio := sdl.open_audio_device_stream(sdl.audio_device_default_playback, &spec, nil, nil)
	if audio != nil {
		sdl.resume_audio_stream_device(audio)
	}

	g := &Game{
		fb:      []u32{len: scr_w * scr_h, init: 0}
		tex:     []u32{len: tex_count * tex_px, init: 0}
		zbuf:    []f32{len: scr_w, init: 0}
		cone:    []int{len: scr_w, init: 0}
		gems:    []Gem{}
		ghosts:  []Ghost{}
		sprites: []Sprite{}
		abuf:    []i16{len: sample_rate * 2, init: 0}
		audio:   audio
		minimap: true
		rng:     u32(sdl.get_ticks()) | 1
	}
	for x := 0; x < scr_w; x++ {
		k := f32(x - scr_w / 2) / f32(scr_w / 2)
		g.cone[x] = int(256 * (1 - 0.4 * k * k))
	}
	gen_textures(&g.tex)
	g.reset()
	$if !@d.title {
		if shot_frames > 0 {
			g.state = s_play
		}
	}

	defer {
		if audio != nil {
			sdl.destroy_audio_stream(audio)
		}
		g.fb.free()
		g.tex.free()
		g.zbuf.free()
		g.cone.free()
		g.gems.free()
		g.ghosts.free()
		g.sprites.free()
		g.abuf.free()
		sdl.destroy_texture(screen)
		sdl.destroy_renderer(ren)
		sdl.destroy_window(win)
		sdl.quit()
	}

	inp := input.make(event_queue_size: 32) or { panic(err.msg()) }
	defer {
		inp.free()
	}
	ev := sdl.Event{}
	last := sdl.get_ticks()
	start_ticks := last
	frames := 0
	fps_t := f32(0)
	fps_n := 0
	fps := 0
	for {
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
		if quit || inp.key_down(.key_esc) {
			break
		}
		now :: sdl.get_ticks()
		$if @d.auto_quit {
			if f32(now - start_ticks) >= f32(@d.auto_quit) * 1000.0 {
				break
			}
		}
		dt := f32(now - last) / 1000
		last = now
		if dt > 0.05 {
			dt = 0.05
		}
		if shot_frames > 0 {
			dt = 1.0 / 60
		}
		mdx := f32(0)
		mdy := f32(0)
		sdl.get_relative_mouse_state(&mdx, &mdy)

		start :: inp.key_pressed(.key_space) || inp.key_pressed(.key_enter)
		if start && g.state != s_play {
			if g.state != s_title {
				g.reset()
			}
			g.state = s_play
			g.sfx(sfx_start)
			sdl.set_window_relative_mouse_mode(win, true)
		}
		if inp.key_pressed(.key_m) {
			g.minimap = !g.minimap
		}
		was_playing :: g.state == s_play
		g.update(dt, &inp, if g.state == s_play { mdx } else { f32(0) })
		if was_playing && g.state != s_play {
			sdl.set_window_relative_mouse_mode(win, false)
		}

		g.render()
		sdl.update_texture(screen, nil, g.fb.data, scr_w * 4)
		sdl.set_render_draw_color(ren, 0, 0, 0, 255)
		sdl.render_clear(ren)
		sdl.render_texture(ren, screen, nil, nil)
		g.hud(ren)
		fps_t += dt
		fps_n++
		if fps_t >= 1 {
			fps = fps_n
			fps_t = 0
			fps_n = 0
		}
		if fps > 0 {
			text(ren, g.view_w - 64, g.view_h - 14, '${fps} fps'@temp, 120, 120, 140)
		}
		frames++
		if shot_frames > 0 && frames == shot_frames {
			surf := sdl.render_read_pixels(ren, nil)
			if surf != nil {
				sdl.save_bmp(surf, c'crypt_shot.bmp')
				sdl.destroy_surface(surf)
			}
			break
		}
		sdl.render_present(ren)
		context.temp_allocator.reset()
	}
}
