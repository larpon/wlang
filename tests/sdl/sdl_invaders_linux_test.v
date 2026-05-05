// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
import os
import vxt

const c_w_source = os.join_path(os.real_path(@VMODROOT), 'cmd', 'w.v')
const c_invaders_example = os.join_path(os.real_path(@VMODROOT), 'examples', 'sdl', 'sdl_compile_time_invaders.w')

fn test_sdl_invaders_fails_without_input() {
	$if linux {
		if !os.exists('libSDL3.so') {
			eprintln('[SKIP] test_sdl_invaders_fails_without_input: libSDL3.so not at CWD ${os.getwd()}')
			return
		}
		if os.getenv('DISPLAY') == '' && os.getenv('WAYLAND_DISPLAY') == '' {
			eprintln('[SKIP] test_sdl_invaders_fails_without_input: no DISPLAY / WAYLAND_DISPLAY')
			return
		}
		v_exe := vxt.vexe()
		assert v_exe != '', 'this test requires the `v` compiler to be installed and executable'

		w_bin := os.join_path(os.vtmp_dir(), 'w_sdl_invaders_test')
		build_res := os.execute('${v_exe} "${c_w_source}" -o "${w_bin}"')
		assert build_res.exit_code == 0, 'failed to build w:\n${build_res.output}'
		assert os.is_executable(w_bin), 'w binary not found at ${w_bin}'
		defer {
			os.rm(w_bin) or {}
		}

		res := os.execute('"${w_bin}" -d timeout=0.5 "${c_invaders_example}"')
		assert res.exit_code != 0, 'expected non-zero exit from `\$error` after 0 kills, but got exit 0:\n${res.output}'
		assert res.output.contains('MISSION FAILED'), 'expected "MISSION FAILED" in output, but got:\n${res.output}'
		eprintln('[OK] sdl invaders compile-time example failed as expected with 0 kills')
	}
}
