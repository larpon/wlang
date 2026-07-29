// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os.input
$import sdl
$import time

frame_arena_bytes :u64: 128 * 1024

struct App {
	cfg         Config
	tune        &Tune
	assets      &Assets
	world       &World
	arena       &mem.Arena
	net         Net
	audio       Audio
	menu        Menu
	keys        input.Input
	win         &sdl.Window
	ren         &sdl.Renderer
	in_menu     bool
	input_hold  f32 // seconds of input swallowed after going from menu -> ingame
	joined      bool
	prev_bomb   [2]bool
	accumulator f32
	clock       time.StopWatch
	last_ms     i64
}

@[params]
struct AppDeps {
	tune  &Tune
	arena &mem.Arena
}

fn make_app(cfg Config, deps AppDeps) App {
	assets :: new_assets()
	return App{
		cfg:         cfg
		tune:        deps.tune
		assets:      assets
		world:       nil
		arena:       deps.arena
		net:         make_net(cfg)
		audio:       make_audio(assets, deps.tune)
		menu:        make_menu()
		keys:        input.make(event_queue_size: 32) or { panic(err.msg()) }
		win:         nil
		ren:         nil
		in_menu:     false
		input_hold:  1.0
		joined:      false
		prev_bomb:   [2]bool{}
		accumulator: 0.0
		clock:       time.new_stopwatch()
		last_ms:     0
	}
}

// Scheme is the half of the keyboard a player steers with.
enum Scheme {
	wasd
	arrows
	both
}

// read_controls returns player controls state from the keyboard.
fn read_controls(keys &input.Input, scheme Scheme) Input {
	inp := Input{}
	if scheme == .wasd || scheme == .both {
		if keys.key_down(.key_a) {
			inp.rot_ccw = true
		}
		if keys.key_down(.key_d) {
			inp.rot_cw = true
		}
		if keys.key_down(.key_w) {
			inp.throttle = true
		}
		if keys.key_down(.key_s) {
			inp.bomb = true
		}
		if keys.key_down(.key_leftshift) || keys.key_down(.key_leftctrl) {
			inp.fire = true
		}
	}
	if scheme == .arrows || scheme == .both {
		if keys.key_down(.key_left) {
			inp.rot_ccw = true
		}
		if keys.key_down(.key_right) {
			inp.rot_cw = true
		}
		if keys.key_down(input.Key.key_up) {
			inp.throttle = true
		}
		if keys.key_down(input.Key.key_down) {
			inp.bomb = true
		}
		if keys.key_down(.key_rightctrl) || keys.key_down(.key_rightshift) || keys.key_down(.key_enter) {
			inp.fire = true
		}
	}
	return inp
}

fn (a &App) start() bool {
	if a.cfg.mode == mode_server {
		if !a.net.start(a.cfg) {
			return false
		}
		a.world = new_world(a.tune, a.net.opts, default_seed)
		println('dogfight: (dedicated) server ready, waiting for players')
		a.clock.restart()
		a.last_ms = 0
		return true
	}
	if !sdl.init(u32((sdl.init_video | sdl.init_audio))) {
		eprintln('dogfight: sdl.init failed')
		return false
	}
	if !a.open_window() {
		return false
	}
	if !a.assets.load(a.ren) {
		return false
	}
	a.audio.open()

	// joined client play by host rules, they are guests :) so no menu for them :O
	a.in_menu = a.cfg.mode != mode_join
	$if @d.autostart {
		a.in_menu = false
	}

	a.net.start(a.cfg)
	a.world = new_world(a.tune, a.menu.opts, default_seed)
	a.world.guest = a.cfg.mode == mode_join
	$if @d.duel {
		a.world.mock_duel()
	}
	a.clock.restart()
	a.last_ms = 0
	return true
}

fn (a &App) open_window() bool {
	window :&sdl.Window: nil
	renderer :&sdl.Renderer: nil
	win_w :: screen_w * a.cfg.scale
	win_h :: screen_h * a.cfg.scale
	if !sdl.create_window_and_renderer(c'Dogfight', win_w, win_h, 0, &window, &renderer) {
		eprintln('dogfight: could not create the window')
		return false
	}
	a.win = window
	a.ren = renderer
	sdl.show_window(window)
	sdl.set_render_vsync(renderer, 1)
	sdl.set_render_draw_blend_mode(renderer, sdl.blendmode_blend)
	// Draw to a 320x200 virtual screen, and let SDL scale it up
	sdl.set_render_scale(renderer, f32(a.cfg.scale), f32(a.cfg.scale))
	return true
}

fn (a &App) shutdown() {
	a.net.stop()
	a.net.free()
	a.audio.close()
	if a.world != nil {
		a.world.free()
		a.world = nil
	}
	a.keys.free()
	a.assets.free()
	if a.ren != nil {
		sdl.destroy_renderer(a.ren)
	}
	if a.win != nil {
		sdl.destroy_window(a.win)
	}
	if a.cfg.mode != mode_server {
		sdl.quit()
	}
}

fn (a &App) run() {
	context.temp_allocator = a.arena.allocator()
	$if @d.audition {
		a.audio.audition_list()
	}
	for {
		if !a.frame() {
			break
		}
	}
	$if @d.autostart {
		w :: a.world
		gb_score :: w.scores[side_gb]
		de_score :: w.scores[side_de]
		gb_x :: int(w.planes[side_gb].x)
		de_x :: int(w.planes[side_de].x)
		println('ran ${w.tick} ticks, scores ${gb_score}:${de_score}, planes at x ${gb_x} and ${de_x}')
	}
}

fn (a &App) frame() bool {
	now :: a.clock.elapsed().milliseconds()
	$if @d.auto_quit {
		if f32(now) >= f32(@d.auto_quit) * 1000.0 {
			return false
		}
	}
	dt_ms := now - a.last_ms
	if dt_ms < 1 {
		dt_ms = 1
	}
	if dt_ms > 100 {
		dt_ms = 100
	}
	a.last_ms = now
	frame_dt :: f32(dt_ms) / 1000.0

	if !a.pump_events() {
		return false
	}
	a.hot_keys()

	keep := true
	if a.in_menu {
		keep = a.menu_frame()
	} else {
		keep = a.game_frame(frame_dt)
	}
	context.temp_allocator.reset()
	return keep
}

fn (a &App) pump_events() bool {
	a.keys.new_frame()
	a.keys.clear()
	sdl.pump_events()
	quit := false
	ev := sdl.Event{}
	for sdl.poll_event(&ev) {
		if ev.type == sdl.event_quit {
			quit = true
		} else if ev.type == sdl.event_key_down || ev.type == sdl.event_key_up {
			if !ev.key.repeat {
				a.keys.send_key(input.key_from_usb_hid(int(ev.key.scancode)), ev.key.down)
			}
		}
	}
	if quit || a.keys.key_down(.key_esc) {
		return false
	}
	return true
}

fn (a &App) hot_keys() {
	if a.keys.key_pressed(.key_m) {
		a.audio.toggle_mute()
	}
	if a.keys.key_pressed(.key_f5) {
		a.tune.reload()
	}
	$if @d.audition {
		if a.keys.key_pressed(.key_f6) {
			a.audio.audition_named()
		}
		if a.keys.key_pressed(.key_f7) {
			a.audio.audition_walk()
		}
		if a.keys.key_pressed(.key_f8) {
			a.audio.audition_nudge_rate(false)
		}
		if a.keys.key_pressed(.key_f9) {
			a.audio.audition_nudge_rate(true)
		}
		if a.keys.key_pressed(.key_f10) {
			a.audio.audition_toggle_repeat()
		}
		if a.keys.key_pressed(.key_f11) {
			a.audio.audition_again()
		}
		a.audio.audition_keep_going()
	}
}

fn (a &App) menu_frame() bool {
	if a.keys.key_pressed(input.Key.key_up) || a.keys.key_pressed(.key_w) {
		a.menu.up()
	}
	if a.keys.key_pressed(input.Key.key_down) || a.keys.key_pressed(.key_s) {
		a.menu.down()
	}
	if a.keys.key_pressed(.key_left) || a.keys.key_pressed(.key_a) || a.keys.key_pressed(.key_right)
		|| a.keys.key_pressed(.key_d) {
		if a.menu.row != menu_row_start {
			a.menu.toggle()
		}
	}
	if a.keys.key_pressed(.key_enter) || a.keys.key_pressed(.key_space) || a.keys.key_pressed(.key_rightctrl)
		|| a.keys.key_pressed(.key_leftctrl) {
		if a.menu.row == menu_row_start {
			a.menu.started = true
		} else {
			a.menu.toggle()
		}
	}

	if a.menu.started {
		a.world.reset(a.menu.opts, default_seed)
		a.net.send_options(a.menu.opts)
		a.in_menu = false
		a.input_hold = a.tune.input_hold
	}

	a.draw_menu()
	$if @d.menu_screenshot {
		a.save_screenshot('${@d.screenshot_path}')
		return false
	}
	sdl.render_present(a.ren)

	a.audio.update_world_sound(a.world, a.net.side, true, false)
	return true
}

fn (a &App) game_frame(frame_dt f32) bool {
	// Pause (in network mode the host controls pause)
	if a.keys.key_pressed(.key_space) && a.cfg.mode != mode_join {
		a.world.paused = !a.world.paused
	}

	in_gb := Input{}
	in_de := Input{}
	if a.input_hold > 0.0 {
		a.input_hold = a.input_hold - frame_dt
	} else {
		a.read_local_input(&in_gb, &in_de)
	}

	// Fixed step should keep simulation ~identical between involved machines
	a.accumulator = a.accumulator + frame_dt
	steps := 0
	for a.accumulator >= tick_dt && steps < 6 {
		a.apply_ai_input(&in_gb, &in_de)
		a.net.before_step(a.world, &in_gb, &in_de)
		a.world.step(in_gb, in_de, tick_dt)
		a.net.after_step(a.world)
		{
			// Prevent bombs dropping on the same frame
			in_gb.bomb = false
			in_de.bomb = false
		}
		a.accumulator = a.accumulator - tick_dt
		steps = steps + 1
		$if @d.screenshot_at {
			// Stop frame on the wanted tick
			if int(a.world.tick) >= int(@d.screenshot_at) {
				break
			}
		}
	}
	if a.accumulator > tick_dt * 6.0 {
		a.accumulator = 0.0
	}

	now_joined :: a.world.should_join(a.joined)
	$if @d.join_probe {
		if now_joined != a.joined {
			w :: a.world
			gap :: int(fabs(shortest_dx(w.planes[side_gb].x, w.planes[side_de].x)))
			if now_joined {
				println('tick ${w.tick}: screens JOINED, gap ${gap}')
			} else {
				println('tick ${w.tick}: screens SPLIT, gap ${gap}')
			}
		}
	}
	a.joined = now_joined
	a.draw_frame(now_joined)
	if a.world.paused {
		a.draw_paused()
	}
	a.draw_net_status()
	$if @d.screenshot_at {
		if int(a.world.tick) >= int(@d.screenshot_at) {
			a.save_screenshot('${@d.screenshot_path}')
			return false
		}
	}
	sdl.render_present(a.ren)

	both :: a.cfg.mode == mode_local || a.cfg.mode == mode_solo
	a.audio.update_world_sound(a.world, a.net.side, both, true)
	return true
}

fn (a &App) read_local_input(in_gb &Input, in_de &Input) {
	if a.cfg.mode == mode_solo {
		gb := read_controls(&a.keys, .both)
		gb.bomb = a.bomb_limiter(.gb, gb.bomb)
		*in_gb = gb
	} else if a.cfg.mode == mode_local {
		gb := read_controls(&a.keys, .wasd)
		de := read_controls(&a.keys, .arrows)
		gb.bomb = a.bomb_limiter(.gb, gb.bomb)
		de.bomb = a.bomb_limiter(.de, de.bomb)
		*in_gb = gb
		*in_de = de
	} else {
		mine := read_controls(&a.keys, .both)
		if a.net.side == .gb {
			mine.bomb = a.bomb_limiter(.gb, mine.bomb)
			*in_gb = mine
		} else {
			mine.bomb = a.bomb_limiter(.de, mine.bomb)
			*in_de = mine
		}
	}
}

// apply_ai_input overwrite the controls of planes not controlled by anyone else.
fn (a &App) apply_ai_input(in_gb &Input, in_de &Input) {
	if a.cfg.mode == mode_solo {
		*in_de = a.world.ai_input(.de, a.world.tick)
	}
	$if @d.demo {
		*in_gb = a.world.ai_input(.gb, a.world.tick)
		*in_de = a.world.ai_input(.de, a.world.tick)
	}
}

// bomb_limiter returns `true` on the *first* frame `side` drops a bomb.
fn (a &App) bomb_limiter(side Side, now bool) bool {
	si :: side.int()
	fired := now && !a.prev_bomb[side]
	a.prev_bomb[side] = now
	return fired
}

fn (a &App) save_screenshot(path string) {
	surf :: sdl.render_read_pixels(a.ren, nil)
	if surf == nil {
		eprintln('dogfight: could not read the framebuffer back')
		return
	}
	if !sdl.save_bmp(surf, path.str) {
		eprintln('dogfight: could not write ${path}')
	} else {
		println('dogfight: wrote ${path}')
	}
	sdl.destroy_surface(surf)
}

fn (a &App) run_server() {
	context.temp_allocator = a.arena.allocator()
	announced := false

	for {
		now :: a.clock.elapsed().milliseconds()
		$if @d.auto_quit {
			if f32(now) >= f32(@d.auto_quit) * 1000.0 {
				break
			}
		}
		delta := now - a.last_ms
		if delta > 100 {
			delta = 100
		}
		a.last_ms = now
		a.accumulator = a.accumulator + f32(delta) / 1000.0

		steps := 0
		for a.accumulator >= tick_dt && steps < 6 {
			in_gb := Input{}
			in_de := Input{}
			a.net.before_step(a.world, &in_gb, &in_de)
			if a.net.ready() {
				if !announced {
					println('dogfight: players connected, fight!')
					announced = true
				}
				a.world.step(in_gb, in_de, tick_dt)
			}
			a.net.after_step(a.world)
			a.accumulator = a.accumulator - tick_dt
			steps = steps + 1
		}
		if a.accumulator > tick_dt * 6.0 {
			a.accumulator = 0.0
		}
		context.temp_allocator.reset()
		time.sleep(2 * time.millisecond)
	}
}
