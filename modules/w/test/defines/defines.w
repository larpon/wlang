// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Often used compile-time defines tests for making programs exit, exit earlier
$import mem
$import os

pub struct FileDefines {
	root_relative_path string
	defines            string // `name=value name=value` etc.
}

// c_faster_exits are the defines of the programs that otherwise run long or until closed.
pub c_faster_exits :: [16]FileDefines{
	FileDefines{root_relative_path: 'examples/sdl/sdl_brick_breaker.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_demoscene.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_crypt.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_neon_warp.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/term_cube.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/cube_text.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/multi_window.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/wayland_window.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/compile_time_invaders.w', defines: 'gfx_window=virtual timeout=0.2 result_splash=0.1'},
	FileDefines{root_relative_path: 'examples/gfx/comptime_click_game_result.w', defines: 'gfx_window=virtual deadline=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/indexed_sprite.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/x11_window.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/gfx/drop_files.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/audio/touch_synth.w', defines: 'gfx_window=virtual auto_quit=0.2'},
	FileDefines{root_relative_path: 'tests/leak/leak_sdl_gameplay.w', defines: 'auto_quit=0.2'},
	// `$test { w_flags: -no-bounds-checking }`
	FileDefines{root_relative_path: 'tests/common/no_bounds_checking_test.w', defines: 'no_bounds_checking=true'},
}

@[params]
pub struct FasterExitsParams {
	as_d_flags bool // `-d name=value` flags instead of `name=value` defines
	allocator  mem.Allocator
}

pub c_no_virtual_env :: 'W_TEST_GFX_NO_VIRTUAL' // set to `1` to show the windows of tested programs

// is_virtual_windows returns `true` if tested programs keep their windows off the desktop, `false` if
// `W_TEST_GFX_NO_VIRTUAL` is set to anything other than `0`.
pub fn is_virtual_windows() bool {
	value :: os.getenv(c_no_virtual_env, context.temp_allocator) or { return true }
	return value == '' || value == '0'
}

// faster_exits returns the `c_faster_exits` defines of `root_relative_path` or `''` if it has none.
// `gfx_window=virtual` defines are left out if `is_virtual_windows()` is `false`.
pub fn faster_exits(root_relative_path string, params FasterExitsParams) string {
	a :: __pick_allocator(params.allocator, context.@allocator)
	is_virtual :: is_virtual_windows()
	for fd in c_faster_exits {
		if fd.root_relative_path != root_relative_path {
			continue
		}
		defines := []string{@allocator: a}
		for define in fd.defines.fields(a) {
			if !is_virtual && define.starts_with('gfx_window=virtual') {
				continue
			}
			defines << if params.as_d_flags { '-d ${define}'@(a) } else { define }
		}
		return defines.join(' ', a)
	}
	return ''
}

// set_headless_env sets the environment variables that keep SDL windows of tested programs invisible
// For keeping `gfx` windows invisible see `gfx_window=virtual` define instead.
pub fn set_headless_env() {
	if !is_virtual_windows() {
		return
	}
	os.setenv('SDL_VIDEO_DRIVER', 'offscreen', true)
}
