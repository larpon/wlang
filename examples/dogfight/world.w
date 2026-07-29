// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
screen_w :: 320
panel_h :: 46
view_h :: 180
screen_h :: view_h + panel_h

split_view_w :: (screen_w - 2) / 2

world_w :: f32(960)

ground_y :: f32(168)

cliff_w :: f32(18)
cliff_top :: f32(30)

river_x0 :: f32(358)
river_x1 :: f32(602)

gb_aa_x :: f32(21)
gb_runway_x0 :: f32(29)
gb_hangar_x :: f32(61)

gb_runway_x1 :: f32(162)
gb_tree_x :: f32(166)

de_tree_x :: f32(784)
de_runway_x0 :: f32(788)
de_hangar_x :: f32(889)
de_runway_x1 :: f32(920)
de_aa_x :: f32(930)

plane_clearance :: f32(5)

sub_clearance :: f32(1)

tree_h :: f32(28)
tree_w :: f32(10)

hangar_w :: f32(32)

aa_w :: f32(16)
aa_h :: f32(8)

enum Side as u8 {
	gb
	de
}

fn (s Side) int() int {
	return int(s)
}

fn (s Side) other() Side {
	if s == .gb {
		return .de
	}
	return .gb
}

fn (s Side) name() string {
	if s == .gb {
		return 'BRITISH'
	}
	return 'GERMAN'
}

// Used as indicies to arrays for faction side
side_gb :: Side.gb.int()
side_de :: Side.de.int()

min_speed :: f32(0.0)

bombs_per_plane :: 2

// Zeppelins
zep_w :: f32(46.0)
zep_h :: f32(14.0)

// Submarines
sub_w :: f32(48.0)
sub_h :: f32(11.0)

score_plane :: 1
score_grounded :: 0
score_bullet :: 3
score_base :: 2
score_other :: 2
score_wrap :: 10000

kill_by_bullet :: 0
kill_by_blast :: 1
kill_by_shell :: 2

max_bullets :: 72
max_bombs :: 10
max_flak :: 40
max_zeppelins :: 3
max_subs :: 3
max_explosions :: 36

pi :: f32(3.14159265)
twopi :: f32(6.28318531)
halfpi :: f32(1.57079633)

// NOTE: The trigonometry is hand rolled instead of taken from `math` (libm) so every machine in a
// networked game computes the exact same world. (libm's implementation can vary between platforms and versions...)
fn wrap_angle(a f32) f32 {
	r := a
	for r > pi {
		r = r - twopi
	}
	for r < -pi {
		r = r + twopi
	}
	return r
}

fn fsin(a f32) f32 {
	x := wrap_angle(a)
	if x > halfpi {
		x = pi - x
	} else if x < -halfpi {
		x = -pi - x
	}
	x2 :: x * x
	x3 :: x2 * x
	x5 :: x3 * x2
	x7 :: x5 * x2
	return x - x3 / 6.0 + x5 / 120.0 - x7 / 5040.0
}

fn fcos(a f32) f32 {
	return fsin(a + halfpi)
}

fn fabs(v f32) f32 {
	if v < 0.0 {
		return -v
	}
	return v
}

fn fmin(a f32, b f32) f32 {
	if a < b {
		return a
	}
	return b
}

fn fmax(a f32, b f32) f32 {
	if a > b {
		return a
	}
	return b
}

fn fclamp(v f32, lo f32, hi f32) f32 {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

fn fsqrt(v f32) f32 {
	if v <= 0.0 {
		return 0.0
	}
	g := v
	if g > 1.0 {
		g = v * 0.5
	}
	for i := 0; i < 12; i++ {
		g = 0.5 * (g + v / g)
	}
	return g
}

fn iabs(v int) int {
	if v < 0 {
		return -v
	}
	return v
}

struct Rng {
	state u32 = 0x2545F491
}

fn (r &Rng) next() u32 {
	x := r.state
	x = x ^ (x << 13)
	x = x ^ (x >> 17)
	x = x ^ (x << 5)
	if x == 0 {
		x = 0x9E3779B9
	}
	r.state = x
	return x
}

// positive returns the next value with the sign bit cleared, so it converts to a positive `int`.
fn (r &Rng) positive() u32 {
	return r.next() & u32(0x7FFFFFFF)
}

fn (r &Rng) int_below(n int) int {
	if n <= 1 {
		return 0
	}
	return int(r.positive() % u32(n))
}

// unit returns a value in `0.0..1.0`
fn (r &Rng) unit() f32 {
	return f32(r.positive() % u32(10000)) / 10000.0
}

// range_f returns a value in `lo..hi`
fn (r &Rng) range_f(lo f32, hi f32) f32 {
	return lo + (hi - lo) * r.unit()
}

fn is_cliff_column(x f32) bool {
	return x < cliff_w || x > world_w - cliff_w
}

fn is_water(x f32) bool {
	return x >= river_x0 && x <= river_x1
}

fn surface_y(x f32) f32 {
	if is_cliff_column(x) {
		return cliff_top
	}
	return ground_y
}

fn fall_floor(x f32) f32 {
	if is_cliff_column(x) {
		return ground_y
	}
	return surface_y(x)
}

fn rest_y(x f32) f32 {
	return surface_y(x) - plane_clearance
}

fn wrap_x(x f32) f32 {
	r := x
	for r < 0.0 {
		r = r + world_w
	}
	for r >= world_w {
		r = r - world_w
	}
	return r
}

fn shortest_dx(a f32, b f32) f32 {
	return b - a
}

fn hits_tree(x f32, y f32) bool {
	if y < ground_y - tree_h || y > ground_y {
		return false
	}
	if fabs(x - gb_tree_x) <= tree_w * 0.5 {
		return true
	}
	if fabs(x - de_tree_x) <= tree_w * 0.5 {
		return true
	}
	return false
}

fn runway_start(t &Tune, side Side) f32 {
	if side == .gb {
		return gb_runway_x0 + t.plane_start_x
	}
	return de_runway_x1 - t.plane_start_x
}

fn spawn_angle(side Side) f32 {
	if side == .gb {
		return 0.0
	}
	return pi
}

fn hangar_x(side Side) f32 {
	if side == .gb {
		return gb_hangar_x
	}
	return de_hangar_x
}

fn aa_x(t &Tune, side Side) f32 {
	if side == .gb {
		return gb_aa_x + t.aa_gun_x
	}
	return de_aa_x - t.aa_gun_x
}

aa_base_y :: ground_y - 2.0

fn aa_y(t &Tune) f32 {
	return aa_base_y - t.aa_gun_y
}

struct Plane {
	side          Side
	x             f32
	y             f32
	angle         f32
	speed         f32
	alive         bool
	on_ground     bool
	stalled       bool
	bombs         int
	throttle      bool
	gun_cooldown  f32
	respawn_timer f32
	prop          f32 // propeller animation phase
	turn_wait     f32
	rev           int // engine rev step
	rev_wait      f32
	engine_on     bool
	air_burst     bool // direct shell hit
	vx            f32 // used while stalled
	vy            f32
	dying         f32
	wreck         f32
	shots         u32
}

fn (p &Plane) crashed() bool {
	if p.y >= rest_y(p.x) {
		return true
	}
	if hits_tree(p.x, p.y) {
		return true
	}
	return false
}

struct Bullet {
	active     bool
	x          f32
	y          f32
	vx         f32
	vy         f32
	life       f32
	owner      Side
	from_plane bool
}

fn (b &Bullet) pierces() bool {
	return !b.from_plane
}

struct Bomb {
	active bool
	x      f32
	y      f32
	vx     f32
	vy     f32
	owner  Side
}

// Flak is an anti-aircraft shell
struct Flak {
	active   bool
	x        f32
	y        f32
	vx       f32
	vy       f32
	fuse     f32
	burst    f32 // NOTE: above zero once it has detonated
	owner    Side
	airburst bool
}

struct Zeppelin {
	active    bool
	side      Side
	x         f32
	y         f32
	vx        f32
	vy        f32
	alt       f32 // altitude
	leaving   bool
	dying     f32 // seconds of burning fall left, 0 == flying
	gun_timer f32
	shots     u32
}

struct Sub {
	active    bool
	side      Side
	x         f32
	y         f32
	vx        f32
	gun_timer f32
	shots     u32
}

struct BaseEquipment {
	alive     bool
	flak      bool
	respawn   f32
	gun_timer f32
	shots     u32
}

struct Explosion {
	active bool
	x      f32
	y      f32
	t      f32
	size   f32
	bob    int
}

struct Options {
	auto_throttle  bool = true
	air_collisions bool
	two_bombs      bool
	max_altitude   bool = true
}

struct Input {
	rot_ccw  bool // stick left
	rot_cw   bool // stick right
	throttle bool // stick forward
	bomb     bool // stick back
	fire     bool // fire button
}

struct World {
	tune       &Tune
	planes     []Plane
	bullets    []Bullet
	bombs      []Bomb
	flak       []Flak
	zeppelins  []Zeppelin
	subs       []Sub
	hangars    []BaseEquipment
	guns       []BaseEquipment
	explosions []Explosion
	scores     []int
	opts       Options
	rng        Rng
	zep_timer  f32
	sub_timer  f32
	tick       u32
	paused     bool
	guest      bool
}

fn new_world(t &Tune, opts Options, seed u32) &World {
	w :: &World{
		tune:       t
		planes:     []Plane{}
		bullets:    []Bullet{}
		bombs:      []Bomb{}
		flak:       []Flak{}
		zeppelins:  []Zeppelin{}
		subs:       []Sub{}
		hangars:    []BaseEquipment{}
		guns:       []BaseEquipment{}
		explosions: []Explosion{}
		scores:     []int{}
		opts:       opts
		rng:        Rng{state: seed}
	}
	w.build(opts, seed)
	return w
}

fn (w &World) build(opts Options, seed u32) {
	w.opts = opts
	w.rng = Rng{state: seed}
	w.tick = 0
	w.paused = false
	w.planes = []Plane{}
	w.bullets = []Bullet{}
	w.bombs = []Bomb{}
	w.flak = []Flak{}
	w.zeppelins = []Zeppelin{}
	w.subs = []Sub{}
	w.hangars = []BaseEquipment{}
	w.guns = []BaseEquipment{}
	w.explosions = []Explosion{}
	w.scores = []int{}
	for i := 0; i < 2; i++ {
		w.planes << Plane{side: Side(i)}
		w.scores << 0
		w.hangars << BaseEquipment{alive: true}
		w.guns << BaseEquipment{alive: true, flak: false}
	}
	for i := 0; i < max_bullets; i++ {
		w.bullets << Bullet{}
	}
	for i := 0; i < max_bombs; i++ {
		w.bombs << Bomb{}
	}
	for i := 0; i < max_flak; i++ {
		w.flak << Flak{}
	}
	for i := 0; i < max_zeppelins; i++ {
		w.zeppelins << Zeppelin{}
	}
	for i := 0; i < max_subs; i++ {
		w.subs << Sub{}
	}
	for i := 0; i < max_explosions; i++ {
		w.explosions << Explosion{}
	}
	w.planes[side_gb] = w.make_plane(.gb)
	w.planes[side_de] = w.make_plane(.de)
	w.zep_timer = 6.0
	w.sub_timer = 9.0
}

fn (w &World) reset(opts Options, seed u32) {
	w.free_lists()
	w.build(opts, seed)
}

fn (w &World) make_plane(side Side) Plane {
	rack := 99
	if w.opts.two_bombs {
		rack = bombs_per_plane
	}
	return Plane{
		side:      side
		x:         runway_start(w.tune, side)
		y:         w.tune.plane_start_y
		angle:     spawn_angle(side)
		speed:     0.0
		alive:     true
		on_ground: true
		stalled:   false
		throttle:  w.opts.auto_throttle
		bombs:     rack
	}
}

fn (w &World) free_lists() {
	w.planes.free()
	w.bullets.free()
	w.bombs.free()
	w.flak.free()
	w.zeppelins.free()
	w.subs.free()
	w.hangars.free()
	w.guns.free()
	w.explosions.free()
	w.scores.free()
}

fn (w &World) free() {
	w.free_lists()
	context.@allocator.free(&void(w))
}
