// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// exe locates the W executable and the modules it imports.
$import mem
$import os

c_wlang_name :: $if @os.windows { 'wlang.exe' } $else { 'wlang' }

@[params]
pub struct WEXEConfig {
	setenv    bool // `true` == set the `W_EXE` env var after W executable has been located
	allocator mem.Allocator
}

// TODO: use a `W_ROOT` env var for all of this - wlang.w should have a special way to register it.
// For external tools, not part of W, wanting to find the W executable (which should be able to have *any* name!)
// ... How do we solve this? There's no other way than to rely on the OS / env vars?

// w returns the path of a W executable, or an error if none is found.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process (currently W registers itself with `setenv: true`...)
// * `wlang` next to the executable that started the process
// * `wlang` in `PATH`
pub fn w(config WEXEConfig) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	env := os.getenv('W_EXE', a) or { ''.clone(a) }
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
	found := os.find_abs_path_of_executable(c_wlang_name, a) or {
		return error('no W executable found'@error)
	}
	a.free(wexe.str)
	return found
}

// module_roots returns the directories searched for `$import`ed modules (allocated via `a`).
// * `<root>/modules` (where <root> is relative to `<root>/cmd/wlang`)
// * `modules` directory *this* file resides in
pub fn module_roots(a mem.Allocator) []string {
	roots := []string{cap: 2, @allocator: a}
	wexe := w(allocator: a) or { ''.clone(a) }
	if wexe != '' {
		cmd_dir := os.dir(wexe, a)
		root := os.dir(cmd_dir, a)
		roots << os.join_path(root, 'modules', a)
		a.free(cmd_dir.str)
		a.free(root.str)
	}
	a.free(wexe.str)
	exe_dir := os.dir(@code.file, a) // `<modules>/w/exe`
	w_dir := os.dir(exe_dir, a)
	source_modules := os.dir(w_dir, a)
	a.free(exe_dir.str)
	a.free(w_dir.str)
	if source_modules in roots {
		a.free(source_modules.str)
	} else {
		roots << source_modules
	}
	return roots
}
