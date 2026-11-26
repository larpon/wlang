// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// exe locates the W executable and the modules it imports.
$import mem
$import os

c_wlang_name :: $if @os.windows { 'wlang.exe' } $else { 'wlang' }

@[params]
pub struct WEXEConfig {
	setenv    bool // `true` == set the `W_EXE` (`w`) or `W_ROOT` (`root`) env var after it has been located
	allocator mem.Allocator
}

// w returns the path of a W executable, or an error if none is found.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process (currently W registers itself with `setenv: true`...)
// * `wlang` next to the executable that started the process
// * `wlang` in `PATH`
pub fn w(config WEXEConfig) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	env :: os.getenv('W_EXE', a) or { ''.clone(a) }
	if env != '' {
		return env
	}
	a.free(env.str)
	path := os.executable(a)
	wexe := os.real_path(path, a)
	a.free(path.str)
	if config.setenv {
		os.setenv('W_EXE', wexe, true)
		return wexe
	}
	dir := os.dir(wexe, a)
	sibling := os.join_path(dir, c_wlang_name, a)
	a.free(dir.str)
	if os.is_executable(sibling, a) {
		a.free(wexe.str)
		return sibling
	}
	a.free(sibling.str)
	found :: os.find_abs_path_of_executable(c_wlang_name, a) or {
		a.free(wexe.str)
		return error('no W executable found'@error)
	}
	a.free(wexe.str)
	return found
}

// name returns the file name of the W executable without `.exe`, or `wlang` if none is found.
pub fn name(a mem.Allocator) string {
	alloc :: __pick_allocator(a, context.@allocator)
	path := w(allocator: alloc) or { return 'wlang'.clone(alloc) }
	file := os.file_name(path, alloc)
	alloc.free(path.str)
	res :: file.trim_string_right('.exe', alloc)
	alloc.free(file.str)
	return res
}

// root returns the W root directory, or an error if none is found.
// The root directory is the directory containing `modules/` and `cmd/`.
// Priorities are:
// * `W_ROOT` (if set, `wlang` registers itself with `setenv: true`)
// * parent of the directory of the executable starting the process (if `modules/builtin` exists)
// * current working directory (if `modules/builtin` exists)
pub fn root(config WEXEConfig) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	env :: os.getenv('W_ROOT', a) or { ''.clone(a) }
	if env != '' {
		return env
	}
	a.free(env.str)
	path := os.executable(a)
	wexe := os.real_path(path, a)
	dir := os.dir(wexe, a)
	r := os.dir(dir, a)
	builtin := os.join_path(r, 'modules', 'builtin', a)
	is_root :: os.is_dir(builtin, a)
	a.free(path.str)
	a.free(wexe.str)
	a.free(dir.str)
	a.free(builtin.str)
	if !is_root {
		a.free(r.str)
		wd := os.getwd(a)
		wd_builtin := os.join_path(wd, 'modules', 'builtin', a)
		is_wd_root :: os.is_dir(wd_builtin, a)
		a.free(wd_builtin.str)
		if !is_wd_root {
			a.free(wd.str)
			return error('no W root found, set `W_ROOT` to the directory holding `modules/`'@error)
		}
		r = wd
	}
	if config.setenv {
		os.setenv('W_ROOT', r, true)
	}
	return r
}

// module_roots returns directories searched for `$import`ed modules (allocated via `a`), `<root>/modules`.
pub fn module_roots(a mem.Allocator) []string {
	alloc :: __pick_allocator(a, context.@allocator)
	roots := []string{cap: 1, @allocator: alloc}
	r := root(allocator: alloc) or { return roots }
	roots << os.join_path(r, 'modules', alloc)
	alloc.free(r.str)
	return roots
}
