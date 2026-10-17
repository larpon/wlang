// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module exe

import os

@[params]
pub struct WEXEConfig {
pub:
	setenv bool // set `W_EXE` when exe is resolved
}

// w returns the path of a W executable.
// Priorities are:
// * `W_EXE` (if set)
// * executable that started the process
pub fn w(config WEXEConfig) string {
	mut wexe := os.getenv('W_EXE')
	if wexe == '' {
		wexe = os.real_path(os.executable())
		if config.setenv {
			os.setenv('W_EXE', wexe, true)
		}
	}
	return wexe
}

// module_roots returns the directories searched for `$import`ed modules: `./modules`, `<root>/modules` of a W
// executable at `<root>/cmd/wlang` and the `modules` of the V module root.
pub fn module_roots() []string {
	return [os.join_path(os.getwd(), 'modules'), os.join_path(os.dir(os.dir(w())), 'modules'),
		os.join_path(@VMODROOT, 'modules')]
}
