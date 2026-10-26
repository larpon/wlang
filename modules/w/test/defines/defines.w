// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// Often used compile-time defines tests for making programs exit, exit earlier

pub struct FileDefines {
	root_relative_path string
	defines            string // `name=value name=value` etc.
}

// c_faster_exits are the defines of the programs that otherwise run long or until closed.
pub c_faster_exits :: [9]FileDefines{
	FileDefines{root_relative_path: 'examples/sdl/sdl_brick_breaker.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_compile_time_invaders.w', defines: 'timeout=0.2 result_splash=0.1'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_comptime_click_game_result.w', defines: 'deadline=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_demoscene.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_indexed_sprite.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_crypt.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'examples/sdl/sdl_neon_warp.w', defines: 'auto_quit=0.2'},
	FileDefines{root_relative_path: 'tests/leak/leak_sdl_gameplay.w', defines: 'auto_quit=0.2'},
	// `$test { w_flags: -no-bounds-checking }`
	FileDefines{root_relative_path: 'tests/common/no_bounds_checking_test.w', defines: 'no_bounds_checking=true'},
}

// faster_exits returns the `c_faster_exits` defines of `root_relative_path` or `''` if it has none.
pub fn faster_exits(root_relative_path string) string {
	for _, fd in c_faster_exits {
		if fd.root_relative_path == root_relative_path {
			return fd.defines
		}
	}
	return ''
}
