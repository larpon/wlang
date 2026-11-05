// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

fn (w &World) award(side Side, points int) {
	si :: side.int()
	w.scores[si] = (w.scores[si] + points) % score_wrap
}

fn (w &World) award_for_kill(target_side Side, points int) {
	w.award(target_side.other(), points)
}

// unused_bullet returns the index of an unused bullet, or -1 if all are busy
fn (w &World) unused_bullet() int {
	for i := 0; i < w.bullets.len; i++ {
		if !w.bullets[i].active {
			return i
		}
	}
	return -1
}

// unused_bomb returns the index of an unused bomb, or -1
fn (w &World) unused_bomb() int {
	for i := 0; i < w.bombs.len; i++ {
		if !w.bombs[i].active {
			return i
		}
	}
	return -1
}

// unused_flak returns the index of an unused flak, or -1
fn (w &World) unused_flak() int {
	for i := 0; i < w.flak.len; i++ {
		if !w.flak[i].active {
			return i
		}
	}
	return -1
}

fn (w &World) add_explosion(x f32, y f32, size f32, bob int) {
	for i := 0; i < w.explosions.len; i++ {
		if !w.explosions[i].active {
			w.explosions[i] = Explosion{
				active: true
				x:      x
				y:      y
				t:      0.0
				size:   size
				bob:    bob
			}
			return
		}
	}
	// All busy. Overwrite oldest, so something is always drawn..
	oldest := 0
	for i := 1; i < w.explosions.len; i++ {
		if w.explosions[i].t > w.explosions[oldest].t {
			oldest = i
		}
	}
	w.explosions[oldest] = Explosion{
		active: true
		x:      x
		y:      y
		t:      0.0
		size:   size
		bob:    bob
	}
}

fn forward_sign(side Side) f32 {
	if side == .gb {
		return 1.0
	}
	return -1.0
}

fn nose_up(angle f32) f32 {
	return -fsin(angle)
}

fn (w &World) kill_plane(side Side, cause int) {
	si :: side.int()
	p := w.planes[si]
	if !p.alive {
		return
	}
	p.alive = false
	p.speed = 0.0
	if p.on_ground {
		w.add_explosion(p.x, p.y + w.tune.boom_plane_dy, 13.0, boom_plane_bob(p.side))
		p.respawn_timer = w.tune.respawn_delay
	} else {
		p.dying = w.tune.twirl_life
		if cause == kill_by_shell {
			p.dying = w.tune.twirl_short
			p.air_burst = true
		}
		p.respawn_timer = w.tune.respawn_delay
	}
	w.planes[si] = p
	w.award_for_kill(side, kill_points(cause, p.on_ground))
}

fn kill_points(cause int, on_ground bool) int {
	if on_ground {
		return score_grounded
	}
	if cause == kill_by_bullet {
		return score_bullet
	}
	return score_plane
}

fn (w &World) crash_plane(side Side) {
	w.down_plane(side, false)
}

fn (w &World) spin_plane_down(side Side) {
	w.down_plane(side, true)
}

fn (w &World) down_plane(side Side, spin bool) {
	si :: side.int()
	p := w.planes[si]
	if !p.alive {
		return
	}
	p.alive = false
	p.speed = 0.0
	if spin {
		p.dying = w.tune.twirl_life
		p.respawn_timer = w.tune.respawn_delay
	} else {
		p.dying = 0.0
		w.break_up(&p)
	}
	w.planes[si] = p
	w.award_for_kill(side, score_plane)
}

fn (w &World) break_up(p &Plane) {
	if is_water(p.x) {
		w.add_explosion(p.x, p.y, 13.0, bob_splash)
		p.wreck = 0.0
		p.respawn_timer = w.tune.respawn_delay
		return
	}
	if p.air_burst {
		w.add_explosion(p.x, p.y, 20.0, bob_big_boom)
		p.wreck = 0.0
		p.respawn_timer = w.tune.respawn_delay
		return
	}
	w.add_explosion(p.x, p.y + w.tune.boom_plane_dy, 13.0, boom_plane_bob(p.side))
	p.wreck = w.tune.wreck_pause
	p.respawn_timer = w.tune.respawn_delay + w.tune.wreck_pause
}

fn (w &World) step_dying(side Side, dt f32) {
	si :: side.int()
	p := w.planes[si]
	p.dying = p.dying - dt
	p.speed = fmin(p.speed + w.tune.twirl_fall_accel * dt, w.tune.twirl_fall_max)

	if !is_cliff_column(p.x) {
		p.x = wrap_x(p.x + fcos(p.angle) * 18.0 * dt)
	}
	floor :: fall_floor(p.x) - plane_clearance

	p.y = p.y + p.speed * dt
	if p.y >= floor {
		p.y = floor
		p.dying = 0.0
		w.break_up(&p)
		w.planes[si] = p
		return
	}
	if p.dying <= 0.0 {
		if p.air_burst {
			p.dying = 0.0
			w.break_up(&p)
			w.planes[si] = p
			return
		}
		p.dying = w.tune.twirl_life
	}
	w.planes[si] = p
}

fn (w &World) step_plane(side Side, inp Input, dt f32) {
	si :: side.int()
	p := w.planes[si]

	if !p.alive {
		if p.dying > 0.0 {
			w.step_dying(side, dt)
			return
		}
		if p.wreck > 0.0 {
			p.wreck = p.wreck - dt
			if p.wreck <= 0.0 {
				p.wreck = 0.0
				w.add_explosion(p.x, p.y + w.tune.boom_plane_dy, 9.0, bob_boom_ground)
			}
		}
		p.respawn_timer = p.respawn_timer - dt
		if p.respawn_timer <= 0.0 {
			p = w.make_plane(side)
		}
		w.planes[si] = p
		return
	}

	if w.opts.auto_throttle {
		p.throttle = true
	} else {
		p.throttle = inp.throttle
	}

	p.prop = p.prop + dt * (6.0 + p.speed * 0.25)
	if p.prop > twopi {
		p.prop = p.prop - twopi
	}

	w.step_engine(&p, dt)

	if p.on_ground {
		w.step_plane_ground(side, inp, dt, p)
		return
	}

	w.step_turn(&p, inp, dt)

	if p.stalled {
		w.step_stalled(&p, dt)
	} else {
		p.speed = p.speed + w.tune.gravity_accel * fsin(p.angle) * dt
		if p.throttle {
			p.speed = p.speed + w.tune.thrust_accel * dt
		}
		p.speed = p.speed - w.tune.drag_coeff * p.speed * p.speed * dt
		p.speed = fclamp(p.speed, min_speed, w.tune.max_speed)

		p.x = wrap_x(p.x + fcos(p.angle) * p.speed * dt)
		p.y = p.y + fsin(p.angle) * p.speed * dt

		if p.speed < w.tune.stall_speed {
			w.enter_stall(&p)
		}
		if p.y < 0.0 && w.opts.max_altitude {
			p.y = 0.0
			w.enter_stall(&p)
		}
	}

	if p.crashed() {
		w.planes[si] = p
		if hits_tree(p.x, p.y) || is_cliff_column(p.x) {
			w.spin_plane_down(side)
		} else {
			w.crash_plane(side)
		}
		return
	}

	w.fire_and_bomb(side, inp, dt, p)
}

fn (w &World) step_plane_ground(side Side, inp Input, dt f32, plane Plane) {
	p := plane
	dir :: forward_sign(side)

	w.step_turn(&p, inp, dt)

	if p.throttle && p.rev >= int(w.tune.move_rev) {
		p.speed = p.speed + w.tune.ground_accel * dt
	} else {
		p.speed = p.speed - w.tune.ground_drag * 18.0 * dt
	}
	p.speed = fclamp(p.speed, 0.0, w.tune.max_speed)
	p.x = wrap_x(p.x + dir * p.speed * dt)

	lift :: nose_up(p.angle)

	si :: side.int()
	if lift < -0.05 {
		w.planes[si] = p
		w.crash_plane(side)
		return
	}
	if fcos(p.angle) * dir < 0.0 {
		w.planes[si] = p
		w.crash_plane(side)
		return
	}

	if lift > 0.03 {
		if p.speed > w.tune.takeoff_speed * 0.55 {
			p.on_ground = false
			p.y = rest_y(p.x) - 1.0
		} else {
			w.planes[si] = p
			w.crash_plane(side)
			return
		}
	}

	if side == .gb {
		if p.x > gb_runway_x1 {
			w.planes[si] = p
			w.spin_plane_down(side)
			return
		}
	} else {
		if p.x < de_runway_x0 {
			w.planes[si] = p
			w.spin_plane_down(side)
			return
		}
	}

	w.fire_and_bomb(side, inp, dt, p)
}

turn_step :: twopi / f32(plane_frames)

fn (w &World) step_turn(p &Plane, inp Input, dt f32) {
	if !inp.rot_ccw && !inp.rot_cw {
		p.turn_wait = 0.0
		return
	}
	p.turn_wait = p.turn_wait - dt
	if p.turn_wait > 0.0 {
		return
	}
	if inp.rot_ccw {
		p.angle = wrap_angle(p.angle - turn_step)
	} else {
		p.angle = wrap_angle(p.angle + turn_step)
	}
	p.turn_wait = w.tune.turn_repeat
}

fn (w &World) step_engine(p &Plane, dt f32) {
	if p.throttle && !p.engine_on {
		p.engine_on = true
		p.rev = 0
		p.rev_wait = 0.0
	}
	if !p.engine_on {
		return
	}
	interval := w.tune.sound_engine_rev_down
	if p.throttle {
		interval = w.tune.sound_engine_rev_up
	}
	if interval < 0.001 {
		interval = 0.001
	}
	p.rev_wait = p.rev_wait + dt
	for p.rev_wait >= interval {
		p.rev_wait = p.rev_wait - interval
		if p.throttle {
			if p.rev < w.tune.engine_top_step() {
				p.rev = p.rev + 1
			}
		} else if p.rev > 0 {
			p.rev = p.rev - 1
		} else {
			p.engine_on = false
		}
	}
}

fn (w &World) enter_stall(p &Plane) {
	if p.stalled {
		return
	}
	p.stalled = true
	p.vx = fcos(p.angle) * p.speed
	p.vy = fsin(p.angle) * p.speed
}

fn (w &World) step_stalled(p &Plane, dt f32) {
	p.vy = p.vy + w.tune.gravity_accel * dt
	p.vx = p.vx - w.tune.stall_drag * p.vx * dt
	p.x = wrap_x(p.x + p.vx * dt)
	p.y = p.y + p.vy * dt

	p.speed = fsqrt(p.vx * p.vx + p.vy * p.vy)
}

fn shortest_angle(from f32, to f32) f32 {
	return wrap_angle(to - from)
}

fn (w &World) fire_and_bomb(side Side, inp Input, dt f32, plane Plane) {
	p := plane

	p.gun_cooldown = p.gun_cooldown - dt

	if inp.fire && p.gun_cooldown <= 0.0 {
		p.gun_cooldown = w.tune.gun_interval()
		p.shots = p.shots + 1
		w.spawn_plane_bullet(p)
	}

	if inp.bomb && p.bombs > 0 {
		slot :: w.unused_bomb()
		if slot >= 0 {
			w.bombs[slot] = Bomb{
				active: true
				x:      p.x
				y:      p.y + 3.0
				vx:     fcos(p.angle) * p.speed
				vy:     0.0
				owner:  side
			}
			if w.opts.two_bombs {
				p.bombs = p.bombs - 1
			}
		}
	}

	w.planes[side.int()] = p
}

fn (w &World) spawn_plane_bullet(p Plane) {
	slot :: w.unused_bullet()
	if slot < 0 {
		return
	}
	cx :: fcos(p.angle)
	sy :: fsin(p.angle)
	muzzle :: w.tune.bullet_speed + p.speed * 0.3
	w.bullets[slot] = Bullet{
		active:     true
		x:          p.x + cx * (w.tune.plane_r + 2.0)
		y:          p.y + sy * (w.tune.plane_r + 2.0)
		vx:         cx * muzzle
		vy:         sy * muzzle
		life:       w.tune.bullet_life
		owner:      p.side
		from_plane: true
	}
}

fn (w &World) step_bullets(dt f32) {
	for i := 0; i < w.bullets.len; i++ {
		b := w.bullets[i]
		if !b.active {
			continue
		}
		b.life = b.life - dt
		if b.life <= 0.0 {
			b.active = false
			w.bullets[i] = b
			continue
		}
		b.x = wrap_x(b.x + b.vx * dt)
		b.y = b.y + b.vy * dt

		if !b.pierces() && (b.y >= surface_y(b.x) || hits_tree(b.x, b.y)) {
			b.active = false
			w.bullets[i] = b
			continue
		}
		if b.y < -40.0 {
			b.active = false
			w.bullets[i] = b
			continue
		}
		w.bullets[i] = b

		hit_plane := false
		for s := 0; s < 2; s++ {
			p :: w.planes[s]
			if !p.alive {
				continue
			}
			if fabs(shortest_dx(b.x, p.x)) < w.tune.plane_r && fabs(b.y - p.y) < w.tune.plane_r {
				w.kill_plane(Side(s), kill_by_bullet)
				hit_plane = true
				break
			}
		}
		if hit_plane && !b.pierces() {
			w.bullets[i].active = false
			continue
		}
		if hit_plane {
			continue
		}

		for z := 0; z < w.zeppelins.len; z++ {
			zp :: w.zeppelins[z]
			if !zp.active {
				continue
			}
			if !b.from_plane && zp.side == b.owner {
				continue
			}
			if zp.dying > 0.0 {
				continue
			}
			if fabs(shortest_dx(b.x, zp.x)) < zep_w * 0.5 && fabs(b.y - zp.y) < zep_h * 0.5 {
				w.kill_zeppelin(z)
				w.bullets[i].active = false
				break
			}
		}
	}
}

fn (w &World) step_bombs(dt f32) {
	for i := 0; i < w.bombs.len; i++ {
		b := w.bombs[i]
		if !b.active {
			continue
		}
		b.vy = b.vy + w.tune.bomb_gravity * dt
		b.x = wrap_x(b.x + b.vx * dt)
		b.y = b.y + b.vy * dt
		w.bombs[i] = b

		for s := 0; s < 2; s++ {
			side :: Side(s)
			if side == b.owner {
				continue
			}
			p :: w.planes[s]
			if !p.alive {
				continue
			}
			if fabs(shortest_dx(b.x, p.x)) < w.tune.plane_r + 1.0 && fabs(b.y - p.y) < w.tune.plane_r + 1.0 {
				w.kill_plane(side, kill_by_blast)
				w.detonate_bomb(i, b)
				break
			}
		}
		if !w.bombs[i].active {
			continue
		}

		for u := 0; u < w.subs.len; u++ {
			sb :: w.subs[u]
			if !sb.active {
				continue
			}
			if fabs(shortest_dx(b.x, sb.x)) < sub_w * 0.5 && fabs(b.y - sb.y) < sub_h + 3.0 {
				w.subs[u].active = false
				w.add_explosion(sb.x, sb.y, 22.0, bob_sub_boom)
				w.award_for_kill(sb.side, score_other)
				w.detonate_bomb(i, b)
				break
			}
		}
		if !w.bombs[i].active {
			continue
		}

		if b.y >= fall_floor(b.x) || hits_tree(b.x, b.y) {
			w.bomb_ground_hit(i, b)
		}
	}
}

fn (w &World) base_respawn() f32 {
	return w.rng.range_f(w.tune.base_respawn_min, w.tune.base_respawn_max)
}

fn (w &World) bomb_ground_hit(index int, b Bomb) {
	for s := 0; s < 2; s++ {
		if w.hangars[s].alive {
			if fabs(shortest_dx(b.x, hangar_x(Side(s)))) < hangar_w * 0.5 + 2.0 {
				w.hangars[s].alive = false
				w.hangars[s].respawn = w.base_respawn()
				w.add_explosion(hangar_x(Side(s)), ground_y, 24.0, bob_boom_ground)
				w.award_for_kill(Side(s), score_base)
			}
		}
		if w.guns[s].alive {
			if fabs(shortest_dx(b.x, aa_x(w.tune, Side(s)))) < aa_w * 0.45 {
				w.guns[s].alive = false
				w.guns[s].respawn = w.tune.aa_respawn
				w.add_explosion(aa_x(w.tune, Side(s)), aa_y(w.tune), 18.0, bob_boom_ground)
				w.award_for_kill(Side(s), score_base)
			}
		}
	}
	w.detonate_bomb(index, b)
}

fn (w &World) detonate_bomb(index int, b Bomb) {
	w.bombs[index].active = false
	w.add_explosion(b.x, b.y, 9.0, bob_small_boom)
	if is_water(b.x) {
		w.add_explosion(b.x, b.y, 15.0, bob_splash)
	}
}

struct Aim {
	x f32
	y f32
}

fn aim_ahead(target Plane, lead f32) Aim {
	return Aim{
		x: target.x + fcos(target.angle) * lead
		y: target.y + fsin(target.angle) * lead
	}
}

fn (w &World) spawn_flak(x f32, y f32, tx f32, ty f32, owner Side, airburst bool, spread f32) {
	slot :: w.unused_flak()
	if slot < 0 {
		return
	}

	w.add_explosion(x, y, 8.0, bob_small_boom)
	dx :: shortest_dx(x, tx) + w.rng.range_f(-spread, spread)
	dy := ty - y + w.rng.range_f(-spread, spread)
	dist :: fmax(fsqrt(dx * dx + dy * dy), 1.0)
	speed :: if airburst { w.tune.flak_speed } else { w.tune.aa_shell_speed }
	w.flak[slot] = Flak{
		active:   true
		x:        x
		y:        y
		vx:       dx / dist * speed
		vy:       dy / dist * speed
		fuse:     if airburst { w.tune.flak_burst_time + dist / speed * 0.55 } else { 4.0 }
		burst:    0.0
		owner:    owner
		airburst: airburst
	}
}

fn (w &World) step_flak(dt f32) {
	for i := 0; i < w.flak.len; i++ {
		f := w.flak[i]
		if !f.active {
			continue
		}

		if f.burst > 0.0 {
			f.burst = f.burst - dt
			if f.burst <= 0.0 {
				f.active = false
			}
			w.flak[i] = f
			if f.active {
				for s := 0; s < 2; s++ {
					p :: w.planes[s]
					if !p.alive || p.on_ground {
						continue
					}
					if fabs(shortest_dx(f.x, p.x)) < w.tune.flak_burst_radius && fabs(f.y - p.y) < w.tune.flak_burst_radius {
						w.kill_plane(Side(s), kill_by_blast)
					}
				}
			}
			continue
		}

		f.x = wrap_x(f.x + f.vx * dt)
		f.y = f.y + f.vy * dt
		f.fuse = f.fuse - dt

		if f.y >= surface_y(f.x) || f.y < -40.0 {
			f.active = false
			w.flak[i] = f
			continue
		}

		if f.airburst {
			if f.fuse <= 0.0 {
				f.burst = w.tune.flak_burst_life
				w.add_explosion(f.x, f.y, 12.0, bob_boom_ground)
				w.flak[i] = f
				continue
			}
			w.flak[i] = f
			continue
		}

		w.flak[i] = f
		if f.fuse <= 0.0 {
			w.flak[i].active = false
			continue
		}
		for s := 0; s < 2; s++ {
			p :: w.planes[s]
			if !p.alive {
				continue
			}
			if fabs(shortest_dx(f.x, p.x)) < w.tune.plane_r && fabs(f.y - p.y) < w.tune.plane_r {
				w.kill_plane(Side(s), kill_by_shell)
				w.add_explosion(f.x, f.y + w.tune.boom_plane_dy, 9.0, bob_boom_ground)
				w.flak[i].active = false
				break
			}
		}
	}
}

fn (w &World) nearest_enemy_plane(side Side, x f32, y f32, range f32) ?Side {
	best := -1
	best_d := range
	for s := 0; s < 2; s++ {
		if Side(s) == side {
			continue
		}
		p :: w.planes[s]
		if !p.alive {
			continue
		}
		dx :: shortest_dx(x, p.x)
		dy :: p.y - y
		d :: fsqrt(dx * dx + dy * dy)
		if d < best_d {
			best_d = d
			best = s
		}
	}
	if best < 0 {
		return none
	}
	return Side(best)
}

fn (w &World) step_zeppelins(dt f32) {
	for i := 0; i < w.zeppelins.len; i++ {
		z := w.zeppelins[i]
		if !z.active {
			continue
		}

		if z.dying > 0.0 {
			z.dying = z.dying - dt
			z.vy = z.vy + w.tune.zep_fall_accel * dt
			z.vx = z.vx - w.tune.zep_fall_drag * z.vx * dt
			z.x = z.x + z.vx * dt
			z.y = z.y + z.vy * dt
			if z.dying <= 0.0 || z.y >= surface_y(z.x) {
				z.active = false
			}
			w.zeppelins[i] = z
			continue
		}

		z.x = z.x + z.vx * dt
		if z.leaving {
			z.vy = z.vy - w.tune.zep_climb_accel * dt
			z.y = z.y + z.vy * dt
			if z.y < -zep_h {
				z.active = false
				w.zeppelins[i] = z
				continue
			}
		} else {
			z.y = z.y + (z.alt - z.y) * fclamp(w.tune.zep_settle * dt, 0.0, 1.0)
			if z.x < cliff_w - zep_w || z.x > world_w - cliff_w + zep_w {
				z.leaving = true
				z.vy = 0.0
			}
		}

		z.gun_timer = z.gun_timer - dt
		if z.gun_timer <= 0.0 {
			if target := w.nearest_enemy_plane(z.side, z.x, z.y, w.tune.zep_range) {
				z.gun_timer = w.tune.zep_gun_interval
				z.shots = z.shots + 1
				w.fire_zeppelin_gun(z, w.planes[target.int()])
			}
		}
		w.zeppelins[i] = z
	}
}

fn (w &World) fire_gun_bullet(x f32, y f32, aim Aim, side Side) bool {
	slot :: w.unused_bullet()
	if slot < 0 {
		return false
	}
	dx :: shortest_dx(x, aim.x)
	dy :: aim.y - y
	dist :: fmax(fsqrt(dx * dx + dy * dy), 1.0)
	w.bullets[slot] = Bullet{
		active:     true
		x:          x
		y:          y
		vx:         dx / dist * w.tune.bullet_speed
		vy:         dy / dist * w.tune.bullet_speed
		life:       w.tune.bullet_life * 1.6
		owner:      side
		from_plane: false
	}
	return true
}

fn (w &World) fire_aa_bullet(x f32, y f32, aim Aim, side Side) {
	if w.fire_gun_bullet(x, y, aim, side) {
		w.add_explosion(x, y, 8.0, bob_small_boom)
	}
}

fn (w &World) kill_zeppelin(index int) {
	z := w.zeppelins[index]
	z.dying = w.tune.zep_fall_life
	z.vy = 0.0
	w.zeppelins[index] = z
	w.award_for_kill(z.side, score_other)
}

fn (w &World) fire_zeppelin_gun(z Zeppelin, target Plane) {
	w.fire_gun_bullet(z.x, z.y, aim_ahead(target, w.tune.aim_lead), z.side)
}

fn (w &World) step_subs(dt f32) {
	for i := 0; i < w.subs.len; i++ {
		s := w.subs[i]
		if !s.active {
			continue
		}
		s.x = s.x + s.vx * dt

		if s.x - sub_w * 0.5 < river_x0 || s.x + sub_w * 0.5 > river_x1 {
			s.active = false
			w.subs[i] = s
			continue
		}

		s.gun_timer = s.gun_timer - dt
		if s.gun_timer <= 0.0 {
			if target := w.nearest_enemy_plane(s.side, s.x, s.y, 240.0) {
				s.gun_timer = w.tune.sub_gun_interval
				s.shots = s.shots + 1
				p :: w.planes[target.int()]

				aim :: aim_ahead(p, w.tune.aim_lead)
				w.spawn_flak(s.x, s.y - sub_h, aim.x, aim.y, s.side, true, 16.0)
			}
		}
		w.subs[i] = s
	}
}

fn (w &World) step_bases(dt f32) {
	for s := 0; s < 2; s++ {
		side :: Side(s)
		h := w.hangars[s]
		if !h.alive && !w.guest {
			h.respawn = h.respawn - dt
			if h.respawn <= 0.0 {
				h.alive = true
			}
		}
		w.hangars[s] = h

		g := w.guns[s]
		if !g.alive && w.guest {
			continue
		}
		if !g.alive {
			g.respawn = g.respawn - dt
			if g.respawn <= 0.0 {
				g.alive = true
				g.flak = !g.flak
				$if @d.aa_probe {
					println('aa: side ${side} respawned flak=${g.flak} bob=${aa_gun_bob(side, g.flak)}')
				}
				g.gun_timer = w.tune.aa_gun_interval
			}
			w.guns[s] = g
			continue
		}

		g.gun_timer = g.gun_timer - dt
		if g.gun_timer <= 0.0 {
			gx :: aa_x(w.tune, side)
			gy :: aa_y(w.tune) - aa_h
			if target := w.nearest_enemy_plane(side, gx, gy, w.tune.aa_range) {
				g.gun_timer = w.tune.aa_gun_interval
				g.shots = g.shots + 1
				p :: w.planes[target.int()]
				aim :: aim_ahead(p, w.tune.aim_lead)
				$if @d.aa_probe {
					println('aa: side ${side} fires flak=${g.flak} bob=${aa_gun_bob(side, g.flak)}')
				}
				if g.flak {
					w.spawn_flak(gx, gy, aim.x, aim.y, side, true, 10.0)
				} else {
					w.fire_aa_bullet(gx, gy, aim, side)
				}
			}
		}
		w.guns[s] = g
	}
}

fn (w &World) spawn_traffic(dt f32) {
	w.zep_timer = w.zep_timer - dt
	if w.zep_timer <= 0.0 {
		w.zep_timer = w.rng.range_f(w.tune.zep_spawn_min, w.tune.zep_spawn_max)
		w.spawn_zeppelin()
	}
	w.sub_timer = w.sub_timer - dt
	if w.sub_timer <= 0.0 {
		w.sub_timer = w.rng.range_f(w.tune.sub_spawn_min, w.tune.sub_spawn_max)
		w.spawn_sub()
	}
}

fn (w &World) zeppelin_flying(side Side) bool {
	for i := 0; i < w.zeppelins.len; i++ {
		if w.zeppelins[i].active && w.zeppelins[i].side == side {
			return true
		}
	}
	return false
}

fn (w &World) spawn_zeppelin() {
	side :: Side(w.rng.int_below(2))
	if w.zeppelin_flying(side) {
		return
	}
	for i := 0; i < w.zeppelins.len; i++ {
		if w.zeppelins[i].active {
			continue
		}
		alt :: w.rng.range_f(cliff_top + 8.0, 92.0)
		x := cliff_w + 4.0
		if side == .de {
			x = world_w - cliff_w - 4.0
		}
		w.zeppelins[i] = Zeppelin{
			active:    true
			side:      side
			x:         x
			y:         -zep_h
			vx:        forward_sign(side) * w.tune.zep_speed
			alt:       alt
			gun_timer: w.tune.zep_gun_interval
		}
		return
	}
}

fn (w &World) spawn_sub() {
	for i := 0; i < w.subs.len; i++ {
		if w.subs[i].active {
			continue
		}
		side :: Side(w.rng.int_below(2))
		x := river_x0 + sub_w * 0.5
		if side == .de {
			x = river_x1 - sub_w * 0.5
		}
		w.subs[i] = Sub{
			active:    true
			side:      side
			x:         x
			y:         ground_y - sub_clearance
			vx:        forward_sign(side) * w.tune.sub_speed
			gun_timer: w.tune.sub_gun_interval * 0.6
		}
		return
	}
}

fn (w &World) step_explosions(dt f32) {
	for i := 0; i < w.explosions.len; i++ {
		e := w.explosions[i]
		if !e.active {
			continue
		}
		e.t = e.t + dt
		if e.t > w.tune.explosion_life_of(e.bob) {
			e.active = false
		}
		w.explosions[i] = e
	}
}

fn (w &World) step_plane_collision() {
	if !w.opts.air_collisions {
		return
	}
	a :: w.planes[side_gb]
	b :: w.planes[side_de]
	if !a.alive || !b.alive {
		return
	}
	if fabs(shortest_dx(a.x, b.x)) < w.tune.plane_r * 1.6 && fabs(a.y - b.y) < w.tune.plane_r * 1.6 {
		w.kill_plane(.gb, kill_by_blast)
		w.kill_plane(.de, kill_by_blast)
	}
}

fn (w &World) step(in_gb Input, in_de Input, dt f32) {
	if w.paused {
		return
	}
	w.tick = w.tick + 1
	w.step_plane(.gb, in_gb, dt)
	w.step_plane(.de, in_de, dt)
	w.step_plane_collision()
	w.step_bullets(dt)
	w.step_bombs(dt)
	w.step_flak(dt)
	w.step_zeppelins(dt)
	w.step_subs(dt)
	w.step_bases(dt)
	w.step_explosions(dt)
	w.spawn_traffic(dt)
}

fn ai_turn(inp &Input, up_is_ccw bool, up bool) {
	if up_is_ccw == up {
		inp.rot_ccw = true
	} else {
		inp.rot_cw = true
	}
}

fn (w &World) ai_input(side Side, tick u32) Input {
	p :: w.planes[side.int()]
	inp := Input{throttle: true}
	if !p.alive {
		return inp
	}

	up_is_ccw :: side == .gb

	if p.on_ground {
		// Roll on runway until speed is high enough
		if p.speed > 44.0 {
			ai_turn(&inp, up_is_ccw, true)
		}
		return inp
	}

	// Pull up hard if close to the ground
	low :: p.y > ground_y - 48.0
	descending :: fsin(p.angle) > 0.0
	if low && descending {
		ai_turn(&inp, up_is_ccw, true)
		return inp
	}

	// Nose down before stall
	if p.speed < w.tune.stall_speed * 1.25 && fsin(p.angle) < 0.0 {
		ai_turn(&inp, up_is_ccw, false)
		return inp
	}

	target :: w.planes[side.other().int()]
	if !target.alive {
		// Nothing to chase. Keep climbing
		if p.y > 90.0 {
			ai_turn(&inp, up_is_ccw, true)
		}
		return inp
	}

	dx :: shortest_dx(p.x, target.x)
	dy :: target.y - p.y
	dist :: fmax(fsqrt(dx * dx + dy * dy), 1.0)
	hx :: fcos(p.angle)
	hy :: fsin(p.angle)

	cross :: hx * dy - hy * dx
	ahead :: hx * dx + hy * dy

	// Prevent following target downwards when too little space below
	if low && dy > 0.0 {
		return inp
	}
	if cross > 0.0 {
		inp.rot_cw = true
	} else {
		inp.rot_ccw = true
	}
	// Stop turning and shoot
	aim :: fabs(cross) / dist
	if ahead > 0.0 && aim < 0.16 {
		inp.rot_cw = false
		inp.rot_ccw = false
		if dist < 170.0 {
			inp.fire = true
		}
	}
	// Try bomb over enemy airfield
	over_base :: fabs(shortest_dx(p.x, runway_start(w.tune, side.other()))) < 34.0
	if over_base && p.y < ground_y - 30.0 && p.y > 60.0 && tick % 40 == 0 {
		inp.bomb = true
	}
	return inp
}

fn (w &World) mock_duel() {
	a := w.planes[side_gb]
	a.x = river_x0 - 40.0
	a.y = 78.0
	a.angle = 0.0
	a.speed = 95.0
	a.on_ground = false
	a.alive = true
	w.planes[side_gb] = a
	b := w.planes[side_de]
	b.x = river_x1 - 60.0
	b.y = 92.0
	b.angle = pi
	b.speed = 95.0
	b.on_ground = false
	b.alive = true
	w.planes[side_de] = b
}
