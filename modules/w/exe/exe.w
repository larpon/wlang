// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// exe locates the W executable and the modules it imports.
$import mem
$import os

@[params]
pub struct WEXEConfig {
	setenv    bool // set `W_EXE` when exe is resolved
	allocator mem.Allocator
}

// w returns the path of a W executable.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process
pub fn w(config WEXEConfig) string {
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
	}
	return wexe
}

// module_roots returns the directories searched for `$import`ed modules (allocated via `a`): `./modules` and
// `<root>/modules` of a W executable at `<root>/cmd/wlang`.
pub fn module_roots(a mem.Allocator) []string {
	roots := []string{cap: 2, @allocator: a}
	wd := os.getwd(a)
	roots << os.join_path(wd, 'modules', a)
	a.free(wd.str)
	wexe := w(allocator: a)
	cmd_dir := os.dir(wexe, a)
	a.free(wexe.str)
	root := os.dir(cmd_dir, a)
	roots << os.join_path(root, 'modules', a)
	a.free(cmd_dir.str)
	a.free(root.str)
	return roots
}
