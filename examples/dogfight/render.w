// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import sdl

struct View {
	x0     int // left "edge" of virtual screen
	w      int // width in virtual pixels
	cam_cx f32 // world x shown at the centre
}

fn set_color(ren &sdl.Renderer, r u8, g u8, b u8) {
	sdl.set_render_draw_color(ren, r, g, b, 255)
}

fn fill_rect(ren &sdl.Renderer, x f32, y f32, w f32, h f32) {
	if w <= 0.0 || h <= 0.0 {
		return
	}
	rect := sdl.FRect{
		x: x
		y: y
		w: w
		h: h
	}
	sdl.render_fill_rect(ren, &rect)
}

fn (v &View) clip(ren &sdl.Renderer) {
	rect := sdl.Rect{
		x: v.x0
		y: 0
		w: v.w
		h: view_h
	}
	sdl.set_render_clip_rect(ren, &rect)
}

fn clip_off(ren &sdl.Renderer) {
	sdl.set_render_clip_rect(ren, nil)
}

fn (v &View) sx(wx f32) f32 {
	d :: shortest_dx(v.cam_cx, wx)
	return f32(v.x0) + f32(v.w) * 0.5 + d
}

fn (v &View) holds(wx f32, margin f32) bool {
	d :: shortest_dx(v.cam_cx, wx)
	return fabs(d) <= f32(v.w) * 0.5 + margin
}

fn hangar_bob(side Side) int {
	if side == .gb {
		return bob_hangar_gb
	}
	return bob_hangar_de
}

fn (a &App) draw_tree(v &View, wx f32) {
	if !v.holds(wx, 12.0) {
		return
	}
	a.assets.draw_bob(a.ren, bob_tree, v.sx(wx), ground_y)
}

fn (a &App) draw_hangar(v &View, side Side, alive bool) {
	wx :: hangar_x(side)
	if !alive || !v.holds(wx, hangar_w) {
		return
	}
	a.assets.draw_bob(a.ren, hangar_bob(side), v.sx(wx), ground_y)
}

fn (a &App) draw_gun(v &View, side Side, e BaseEquipment) {
	wx :: aa_x(a.tune, side)
	if !e.alive || !v.holds(wx, aa_w * 2.0) {
		return
	}
	a.assets.draw_bob(a.ren, aa_gun_bob(side, e.flak), v.sx(wx), aa_y(a.tune))
}

fn (a &App) draw_sky(v &View) {
	t :: a.tune
	bands :: int(t.sky_bands)
	set_color(a.ren, tune_u8(t.sky_base_r), tune_u8(t.sky_base_g), tune_u8(t.sky_base_b))
	fill_rect(a.ren, f32(v.x0), 0.0, f32(v.w), f32(view_h))
	for i := 0; i < bands; i++ {
		k :: f32(i) / f32(bands)
		r :: t.sky_top_r + (t.sky_base_r - t.sky_top_r) * k
		g :: t.sky_top_g + (t.sky_base_g - t.sky_top_g) * k
		b :: t.sky_top_b + (t.sky_base_b - t.sky_top_b) * k
		set_color(a.ren, tune_u8(r), tune_u8(g), tune_u8(b))
		fill_rect(a.ren, f32(v.x0), f32(i) * t.sky_band_h, f32(v.w), t.sky_band_h)
	}
}

fn (a &App) draw_backdrop(v &View) {
	spr :: a.assets.background_frame(a.world.tick, a.tune.water_cycle_hz, a.tune.water_flows_left > 0.0)
	if spr.tex == nil {
		return
	}
	src :: sdl.FRect{
		x: v.cam_cx - f32(v.w) * 0.5
		y: 0.0
		w: f32(v.w)
		h: f32(view_h)
	}
	dst :: sdl.FRect{
		x: f32(v.x0)
		y: 0.0
		w: f32(v.w)
		h: f32(view_h)
	}
	sdl.render_texture(a.ren, spr.tex, &src, &dst)
}

cloud_speed :: f32(5.0)
cloud_fat_y :: f32(18.0)
cloud_thin_y :: f32(44.0)

fn (a &App) draw_clouds(v &View) {
	a.draw_cloud(v, bob_cloud, 1.0, cloud_fat_y)
	a.draw_cloud(v, bob_haze, -1.0, cloud_thin_y)
}

fn (a &App) draw_cloud(v &View, bob int, dir f32, y f32) {
	spr :: a.assets.bob(bob)
	if spr.tex == nil {
		return
	}
	margin :: f32(spr.w)
	span :: world_w + margin * 2.0
	lap :: int(span / (cloud_speed * tick_dt))
	if lap < 1 {
		return
	}
	gone :: f32(int(a.world.tick) % lap) * tick_dt * cloud_speed
	wx := -margin + gone
	if dir < 0.0 {
		wx = world_w + margin - gone
	}
	if !v.holds(wx, margin) {
		return
	}
	spr.draw(a.ren, v.sx(wx) - f32(spr.w) * 0.5, y)
}

fn (a &App) draw_plane_shadow(v &View, p Plane) {
	a.assets.draw_bob(a.ren, bob_plane_shadow, v.sx(p.x), a.tune.shadow_y)
}

fn (a &App) draw_plane(v &View, p Plane, tick u32) {
	if !v.holds(p.x, 20.0) {
		return
	}
	if !p.alive && p.dying <= 0.0 {
		return
	}
	a.draw_plane_shadow(v, p)
	if p.dying > 0.0 {
		// Shot down / spinning
		a.assets.draw_bob(a.ren, bob_trail_smoke, v.sx(p.x), p.y)
		a.assets.draw_bob(a.ren, spin_bob(p.side, tick), v.sx(p.x), p.y)
		return
	}
	a.assets.draw_bob(a.ren, plane_bob(p.side, p.angle), v.sx(p.x), p.y)
}

fn (a &App) draw_zeppelin(v &View, z Zeppelin) {
	if !z.active || !v.holds(z.x, zep_w) {
		return
	}
	if z.dying > 0.0 {
		life :: a.tune.zep_fall_life
		gone :: fclamp(life - z.dying, 0.0, life)
		flash :: a.tune.zep_flash_life
		if gone < flash {
			n :: boom_frames(bob_big_boom)
			fr := int(gone / flash * f32(n))
			if fr >= n {
				fr = n - 1
			}
			a.assets.draw_bob(a.ren, bob_big_boom + fr, v.sx(z.x), z.y)
			return
		}
		left :: fmax(life - flash, 0.001)
		frames :: boom_frames(bob_zeppelin_boom)
		boom_frame := int((gone - flash) / left * f32(frames))
		if boom_frame >= frames {
			boom_frame = frames - 1
		}
		if boom_frame < 0 {
			boom_frame = 0
		}
		a.assets.draw_bob(a.ren, bob_zeppelin_boom + boom_frame, v.sx(z.x), z.y)
		return
	}
	b :: if z.side == .gb { bob_zeppelin_gb } else { bob_zeppelin_de }
	a.assets.draw_bob(a.ren, b, v.sx(z.x), z.y)
}

fn (a &App) draw_sub(v &View, s Sub) {
	if !s.active || !v.holds(s.x, sub_w) {
		return
	}
	base :: if s.side == .gb { bob_sub_gb } else { bob_sub_de }

	a.assets.draw_bob(a.ren, base + sub_surface_frames - 1, v.sx(s.x), s.y)
}

fn (a &App) draw_bullets(v &View) {
	w :: a.world
	for i := 0; i < w.bullets.len; i++ {
		b :: w.bullets[i]
		if !b.active || !v.holds(b.x, 4.0) {
			continue
		}
		a.assets.draw_bob(a.ren, bob_bullet, v.sx(b.x), b.y)
	}
}

fn (a &App) draw_bombs(v &View) {
	w :: a.world
	for i := 0; i < w.bombs.len; i++ {
		b :: w.bombs[i]
		if !b.active || !v.holds(b.x, 6.0) {
			continue
		}
		a.assets.draw_bob(a.ren, bob_bomb, v.sx(b.x), b.y)
	}
}

fn (a &App) draw_flak(v &View) {
	w :: a.world
	for i := 0; i < w.flak.len; i++ {
		f :: w.flak[i]
		if !f.active || f.burst <= 0.0 || !v.holds(f.x, 24.0) {
			continue
		}

		k :: 1.0 - f.burst / a.tune.flak_burst_life
		burst_frame := int(k * f32(flak_frames))
		if burst_frame >= flak_frames {
			burst_frame = flak_frames - 1
		}
		a.assets.draw_bob(a.ren, bob_flak + burst_frame, v.sx(f.x), f.y)
	}
}

fn (a &App) draw_explosions(v &View) {
	w :: a.world
	for i := 0; i < w.explosions.len; i++ {
		e :: w.explosions[i]
		if !e.active || !v.holds(e.x, e.size * 2.0) {
			continue
		}
		frames :: boom_frames(e.bob)
		boom_frame := int(e.t / a.tune.explosion_life_of(e.bob) * f32(frames))
		if boom_frame >= frames {
			boom_frame = frames - 1
		}
		a.assets.draw_bob(a.ren, e.bob + boom_frame, v.sx(e.x), e.y)
	}
}

// draw_view renders the battlefield *as seen through one viewport*
fn (a &App) draw_view(v &View) {
	w :: a.world
	v.clip(a.ren)

	a.draw_sky(v)
	a.draw_backdrop(v)
	a.draw_tree(v, gb_tree_x)
	a.draw_tree(v, de_tree_x)
	for s := 0; s < 2; s++ {
		a.draw_hangar(v, Side(s), w.hangars[s].alive)
		a.draw_gun(v, Side(s), w.guns[s])
	}
	for i := 0; i < w.subs.len; i++ {
		a.draw_sub(v, w.subs[i])
	}
	a.draw_bombs(v)
	a.draw_flak(v)
	a.draw_bullets(v)
	a.draw_plane(v, w.planes[side_gb], w.tick)
	a.draw_plane(v, w.planes[side_de], w.tick)
	for i := 0; i < w.zeppelins.len; i++ {
		a.draw_zeppelin(v, w.zeppelins[i])
	}
	a.draw_clouds(v)
	a.draw_explosions(v)
	clip_off(a.ren)
}

fn (w &World) should_join(joined_now bool) bool {
	a :: w.planes[side_gb]
	b :: w.planes[side_de]
	if !a.alive || !b.alive {
		return joined_now
	}

	gap :: fabs(a.x - b.x)
	if joined_now {
		return gap < w.tune.split_distance
	}
	return gap < w.tune.join_distance
}

fn (w &World) joined_centre() f32 {
	a :: w.planes[side_gb]
	b :: w.planes[side_de]
	return clamp_camera((a.x + b.x) * 0.5, screen_w)
}

fn (w &World) camera_for(side Side) f32 {
	return clamp_camera(w.planes[side].x, split_view_w)
}

fn clamp_camera(cx f32, vw int) f32 {
	half :: f32(vw) * 0.5
	return fclamp(cx, half, world_w - half)
}

fn (a &App) draw_divider() {
	set_color(a.ren, 18, 20, 30)
	fill_rect(a.ren, f32(split_view_w), 0.0, 2.0, f32(view_h))
}

fn (a &App) draw_frame(joined bool) {
	set_color(a.ren, 0, 0, 0)
	sdl.render_clear(a.ren)

	if joined {
		v := View{
			x0:     0
			w:      screen_w
			cam_cx: a.world.joined_centre()
		}
		a.draw_view(&v)
	} else {
		left := View{
			x0:     0
			w:      split_view_w
			cam_cx: a.world.camera_for(.gb)
		}
		right := View{
			x0:     split_view_w + 2
			w:      split_view_w
			cam_cx: a.world.camera_for(.de)
		}
		a.draw_view(&left)
		a.draw_view(&right)
		a.draw_divider()
	}

	a.draw_panel()
}

fn (a &App) draw_net_status() {
	if a.net.status == '' {
		return
	}
	set_color(a.ren, 0, 0, 0)
	fill_rect(a.ren, 20.0, 88.0, 280.0, 16.0)
	set_color(a.ren, 240, 224, 58)
	sdl.render_debug_text(a.ren, 28.0, 94.0, a.net.status.str)
}

fn (a &App) draw_paused() {
	set_color(a.ren, 0, 0, 0)
	fill_rect(a.ren, 108.0, 60.0, 104.0, 22.0)
	set_color(a.ren, 240, 224, 58)
	sdl.render_debug_text(a.ren, 120.0, 68.0, c'-- PAUSED --')
}
