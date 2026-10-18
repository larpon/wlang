// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import w.build

const c_invaders_example = os.join_path(os.real_path(@VMODROOT), 'examples', 'sdl', 'sdl_compile_time_invaders.w')

fn test_sdl_invaders_fails_without_input() {
	$if linux {
		if !os.exists('libSDL3.so') {
			assert false, '${@FN}: libSDL3.so not at "${os.getwd()}" run the test from the project root'
		}
		if os.getenv('DISPLAY') == '' && os.getenv('WAYLAND_DISPLAY') == '' {
			assert false, '${@FN}: no DISPLAY / WAYLAND_DISPLAY'
		}

		w_bin := build.w(name: 'w_sdl_invaders_test') or { panic(err) }

		res := os.execute('"${w_bin}" -d timeout=0.5 -d result_splash=0.1 run "${c_invaders_example}"')
		assert res.exit_code != 0, 'expected non-zero exit from `\$error` after 0 kills, but got exit 0:\n${res.output}'
		assert res.output.contains('MISSION FAILED'), 'expected "MISSION FAILED" in output, but got:\n${res.output}'
		eprintln('[OK] sdl invaders compile-time example failed as expected with 0 kills')
	}
}
