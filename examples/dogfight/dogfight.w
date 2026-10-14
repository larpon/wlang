// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Dogfight a (networked) W (re)implementation of Richard Ling's 1990 Amiga game of the same name.
//
// I have fond memories of playing this as a kid with my friends, so being able to do this ~30 years later
// brings me joy.
// - Lars
//
// Command line options:
//   dogfight --local             two players, one keyboard, 1 screen (the original was 2 joysticks IIRC)
//   dogfight --host              host a game and play as the British
//   dogfight --join <host>       join a game and play as the German
//   dogfight --server            a dedicated host with no window
$import mem

$load './common.w'
$load './tune.w'
$load './world.w'
$load './sprites.w'
$load './assets.w'
$load './world_sim.w'
$load './font.w'
$load './panel.w'
$load './render.w'
$load './menu.w'
$load './audio.w'
$load './netgame.w'
$load './app.w'

fn main() {
	cfg :: make_config(arguments())
	if !cfg.ok {
		println('')
		usage_text()
		return
	}
	if cfg.usage {
		usage_text()
		return
	}

	tune :: new_tune()
	tune.load(tune_path())
	if cfg.dump_tune {
		print(tune.dump())
		tune.free()
		return
	}

	arena := mem.make_arena(cap: frame_arena_bytes)
	app := make_app(cfg, tune: tune, arena: &arena)
	if app.start() {
		if cfg.mode == mode_server {
			app.run_server()
		} else {
			app.run()
		}
	}
	app.shutdown()
	arena.free()
	tune.free()
}
