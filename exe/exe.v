// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module exe

import os

const c_wlang_name = $if windows { 'wlang.exe' } $else { 'wlang' }

@[params]
pub struct WEXEConfig {
pub:
	setenv bool // `true` == set the `W_EXE` env var after W executable has been located
}

// w returns the path of a W executable, or an error if none is found.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process (currently W registers itself with `setenv: true`...)
// * `wlang` next to the executable that started the process
// * `wlang` in `PATH`
pub fn w(config WEXEConfig) !string {
	wexe := os.getenv('W_EXE')
	if wexe != '' {
		return wexe
	}
	path := os.real_path(os.executable())
	if config.setenv {
		os.setenv('W_EXE', path, true)
		return path
	}
	sibling := os.join_path(os.dir(path), c_wlang_name)
	if os.is_executable(sibling) {
		return sibling
	}
	return os.find_abs_path_of_executable(c_wlang_name) or { error('no W executable found') }
}

// module_roots returns the directories searched for `$import`ed modules (allocated via `a`).
// * `./modules`
// * `<root>/modules` (where <root> is relative to `<root>/cmd/wlang`)
pub fn module_roots() []string {
	mut roots := [os.join_path(os.getwd(), 'modules')]
	if wexe := w() {
		roots << os.join_path(os.dir(os.dir(wexe)), 'modules')
	}
	roots << os.join_path(@VMODROOT, 'modules') // TODO: this should not be in selfhosted W
	return roots
}
