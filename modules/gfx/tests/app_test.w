// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import gfx
$import os
$import os.input
$import w.exe

c_app_virtual_testdata :: '${@code.dir}/testdata/app_virtual.w'

struct CountingApp {
	quit_after     u64
	init_count     int
	fixed_count    int
	frame_count    int
	quit_count     int
	quit_result    gfx.AppResult
	last_frame     gfx.Frame
	is_time_sorted bool = true
}

fn (a &CountingApp) init(c &gfx.Context) gfx.AppResult {
	a.init_count++
	return .running
}

fn (a &CountingApp) event(c &gfx.Context, event &input.Event) gfx.AppResult {
	return .running
}

fn (a &CountingApp) fixed_update(c &gfx.Context, dt f64) {
	a.fixed_count++
}

fn (a &CountingApp) frame(c &gfx.Context, frame &gfx.Frame) gfx.AppResult {
	if frame.time < a.last_frame.time || frame.dt < 0.0 || frame.alpha < 0.0 || frame.alpha >= 1.0 {
		a.is_time_sorted = false
	}
	a.last_frame = *frame
	a.frame_count++
	if frame.index + 1 >= a.quit_after {
		return .success
	}
	return .running
}

fn (a &CountingApp) quit(c &gfx.Context, result gfx.AppResult) {
	a.quit_count++
	a.quit_result = result
}

struct MinimalApp {
	frame_count int
}

fn (a &MinimalApp) init(c &gfx.Context) gfx.AppResult {
	return .running
}

fn (a &MinimalApp) frame(c &gfx.Context, frame &gfx.Frame) gfx.AppResult {
	a.frame_count++
	if frame.fixed_dt != 0.0 {
		return .failure
	}
	return if a.frame_count == 3 { .success } else { .running }
}

struct FailingInitApp {
	frame_count int
	quit_result gfx.AppResult
}

fn (a &FailingInitApp) init(c &gfx.Context) gfx.AppResult {
	return .failure
}

fn (a &FailingInitApp) frame(c &gfx.Context, frame &gfx.Frame) gfx.AppResult {
	a.frame_count++
	return .running
}

fn (a &FailingInitApp) quit(c &gfx.Context, result gfx.AppResult) {
	a.quit_result = result
}

fn test_run_calls_all_callbacks() {
	app := &CountingApp{
		quit_after: 5
	}
	defer {
		context.@allocator.free(app)
	}
	result := gfx.run(app, fixed_rate: 1000.0)
	assert result == .success
	assert app.init_count == 1
	assert app.frame_count == 5
	assert app.quit_count == 1
	assert app.quit_result == .success
	assert app.last_frame.index == u64(4)
	assert app.last_frame.fixed_dt == 0.001
	assert app.is_time_sorted
}

fn test_run_without_optional_callbacks() {
	app := &MinimalApp{}
	defer {
		context.@allocator.free(app)
	}
	assert gfx.run(app) == .success
	assert app.frame_count == 3
}

fn test_run_quits_in_init() {
	app := &FailingInitApp{}
	defer {
		context.@allocator.free(app)
	}
	assert gfx.run(app) == .failure
	assert app.frame_count == 0
	assert app.quit_result == .failure
}

fn test_run_passes_window_events() {
	a := context.temp_allocator
	w_bin :: exe.w(allocator: a) or { panic(err.msg()) }
	res := os.execute('"${w_bin}" -d gfx_window=virtual -b vm run "${c_app_virtual_testdata}"'@(a), a)
	assert res.exit_code == 0, 'app run failed:\n${res.output}'
	assert res.output.contains('app virtual ok'), 'app run did not complete:\n${res.output}'
}
