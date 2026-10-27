// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module exe

import os

const c_wlang_name = $if windows { 'wlang.exe' } $else { 'wlang' }

@[params]
pub struct WEXEConfig {
pub:
	setenv bool // `true` == set the `W_EXE` (`w`) or `W_ROOT` (`root`) env var after it has been located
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

// root returns the W root directory, or an error if none is found.
// The root directory is the directory containing `modules/` and `cmd/`.
// Priorities are:
// * `W_ROOT` (if set, `wlang` registers itself with `setenv: true`)
// * parent of the directory of the executable starting the process - if it has `modules/builtin`
pub fn root(config WEXEConfig) !string {
	env := os.getenv('W_ROOT')
	if env != '' {
		return env
	}
	r := os.dir(os.dir(os.real_path(os.executable())))
	if !os.is_dir(os.join_path(r, 'modules', 'builtin')) {
		return error('no W root found, set `W_ROOT` to the directory holding `modules/`')
	}
	if config.setenv {
		os.setenv('W_ROOT', r, true)
	}
	return r
}

// module_roots returns the directories searched for `$import`ed modules, `<root>/modules`.
pub fn module_roots() []string {
	r := root() or { return [] }
	return [os.join_path(r, 'modules')]
}
