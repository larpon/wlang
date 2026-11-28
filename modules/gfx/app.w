// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import math
$import os.input
$import time

pub enum AppResult {
	running // keep running the app
	success // quit the app, it succeeded
	failure // quit the app, it failed
}

@[params]
pub struct AppDesc {
	gfx            Desc // configures the `Context` of the app
	fixed_rate     f64 = 60.0 // calls of `fixed_update` per second
	max_frame_time f64 = 0.25 // longest `Frame.dt` in seconds, a stall does not fast forward the app
}

pub struct Frame {
	index    u64 // number of the frame, the first frame is `0`
	time     f64 // seconds since the first frame
	dt       f64 // seconds since the previous frame, snapped to the display refresh, at most `AppDesc.max_frame_time`
	fixed_dt f64 // seconds simulated by one `fixed_update`, `0.0` if the app has no `fixed_update`
	alpha    f64 // fraction of a `fixed_update` not simulated yet
}

@[c_abi]
alias AppInitFn = fn (app &void, c &Context) AppResult

@[c_abi]
alias AppEventFn = fn (app &void, c &Context, event &input.Event) AppResult

@[c_abi]
alias AppFixedUpdateFn = fn (app &void, c &Context, dt f64)

@[c_abi]
alias AppFrameFn = fn (app &void, c &Context, frame &Frame) AppResult

@[c_abi]
alias AppQuitFn = fn (app &void, c &Context, result AppResult)

// c_snap_refresh_rates are refresh rates in Hz of common displays
c_snap_refresh_rates :: [12]f64{30.0, 50.0, 60.0, 72.0, 75.0, 90.0, 100.0, 120.0, 144.0, 165.0, 240.0, 360.0}
c_snap_tolerance :: 0.0002 // seconds

struct AppLoop {
	desc            AppDesc
	c               &Context
	app             &void
	init_fn         &void
	event_fn        &void // `nil` if the app has no `event`
	fixed_update_fn &void // `nil` if the app has no `fixed_update`
	frame_fn        &void
	quit_fn         &void // `nil` if the app has no `quit`
	frame           Frame
	start_ns        u64
	last_ns         u64
	dt_residue      f64 // frame time not in `Frame.dt` yet, snapping does not lose time
	accumulator     f64 // seconds not simulated by `fixed_update` yet
	result          AppResult
}

// run creates a `Context` and runs app `app`, which is a reference to a struct with methods (`App` is the struct):
//
// ```w
// fn (a &App) init(c &gfx.Context) gfx.AppResult // required, called once before the first frame
// fn (a &App) event(c &gfx.Context, event &input.Event) gfx.AppResult // all window and gamepad events
// fn (a &App) fixed_update(c &gfx.Context, dt f64) // `AppDesc.fixed_rate` times per second, `dt` is constant
// fn (a &App) frame(c &gfx.Context, frame &gfx.Frame) gfx.AppResult // required, once per displayed frame
// fn (a &App) quit(c &gfx.Context, result gfx.AppResult) // called once, the `Context` is freed after it
// ```
//
// A callback returning `.success` or `.failure` quits the app. run returns the result of the app, except in a
// browser (`-os wasm32_emcc`), where the browser calls `frame` for each animation frame and run never returns.
// NOTE: `app` must be heap allocated since it outlives the stack of `main` in browsers
pub fn run(app &$T, desc AppDesc) AppResult {
	allocator :: __pick_allocator(desc.gfx.allocator, context.@allocator)
	app_loop := &AppLoop{
		desc:       desc
		app:        &void(app)
		init_fn:    &void(T.init)
		frame_fn:   &void(T.frame)
		@allocator: allocator
	}
	$for m in $typeof(T).methods {
		$if m.name == 'event' {
			app_loop.event_fn = &void(T.event)
		}
		$if m.name == 'fixed_update' {
			app_loop.fixed_update_fn = &void(T.fixed_update)
		}
		$if m.name == 'quit' {
			app_loop.quit_fn = &void(T.quit)
		}
	}
	app_loop.c = new(desc.gfx) or {
		eprintln('gfx: app has no context: ${err.msg()}'@temp)
		allocator.free(app_loop)
		return .failure
	}
	if app_loop.fixed_update_fn != nil && desc.fixed_rate > 0.0 {
		app_loop.frame.fixed_dt = 1.0 / desc.fixed_rate
	}
	init :: AppInitFn(app_loop.init_fn)
	app_loop.result = init(app_loop.app, app_loop.c)
	if app_loop.result != .running {
		return app_loop.finish()
	}
	app_loop.start_ns = time.sys_mono_now()
	app_loop.last_ns = app_loop.start_ns
	$if @os.wasm32_emcc {
		// `requestAnimationFrame` calls `app_loop_browser_frame`
		emscripten_set_main_loop_arg(&void(app_loop_browser_frame), app_loop, 0, true)
		return .running
	} $else {
		for app_loop.result == .running {
			app_loop.step()
		}
		return app_loop.finish()
	}
}

// step steps one frame.
fn (l &AppLoop) step() {
	now_ns :: time.sys_mono_now()
	l.frame.time = f64(now_ns - l.start_ns) / 1e9
	if l.frame.index > u64(0) {
		elapsed :: f64(now_ns - l.last_ns) / 1e9 + l.dt_residue
		dt :: snap_frame_dt(elapsed)
		l.dt_residue = elapsed - dt
		l.frame.dt = math.min(dt, l.desc.max_frame_time)
	}
	l.last_ns = now_ns
	event := input.Event{}
	for l.c.poll_event(&event) {
		if !l.handle_event(&event) {
			return
		}
	}
	for l.c.poll_gamepad(&event) {
		if !l.handle_event(&event) {
			return
		}
	}
	if l.frame.fixed_dt > 0.0 {
		fixed_update :: AppFixedUpdateFn(l.fixed_update_fn)
		l.accumulator += l.frame.dt
		for l.accumulator >= l.frame.fixed_dt {
			fixed_update(l.app, l.c, l.frame.fixed_dt)
			l.accumulator -= l.frame.fixed_dt
		}
		l.frame.alpha = l.accumulator / l.frame.fixed_dt
	}
	frame :: AppFrameFn(l.frame_fn)
	l.result = frame(l.app, l.c, &l.frame)
	l.frame.index++
	context.temp_allocator.reset()
}

fn (l &AppLoop) handle_event(event &input.Event) bool {
	if l.event_fn == nil {
		return true
	}
	event_fn :: AppEventFn(l.event_fn)
	l.result = event_fn(l.app, l.c, event)
	return l.result == .running
}

fn (l &AppLoop) finish() AppResult {
	result :: l.result
	if l.quit_fn != nil {
		quit :: AppQuitFn(l.quit_fn)
		quit(l.app, l.c, result)
	}
	allocator :: l.c.allocator
	l.c.free()
	allocator.free(l)
	return result
}

fn snap_frame_dt(dt f64) f64 {
	for rate in c_snap_refresh_rates {
		period :: 1.0 / rate
		if math.abs(dt - period) < c_snap_tolerance {
			return period
		}
	}
	return dt
}

$if @os.wasm32_emcc {
	libemscripten_app :: $system_library 'emscripten'

	$c libemscripten_app {
		#include <emscripten.h>
	}

	fn emscripten_set_main_loop_arg(func &void, arg &void, fps int, simulate_infinite_loop bool) $foreign libemscripten_app
	fn emscripten_cancel_main_loop() $foreign libemscripten_app

	// app_loop_browser_frame runs one frame of app loop `app_loop` for each `requestAnimationFrame` in the browser
	fn app_loop_browser_frame(app_loop &AppLoop) {
		app_loop.step()
		if app_loop.result != .running {
			emscripten_cancel_main_loop()
			app_loop.finish()
		}
	}
}
