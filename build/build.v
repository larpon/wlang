// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module build

import os
import w.vxt

const c_w_source = os.join_path(os.real_path(@VMODROOT), 'cmd', 'wlang.v')

@[params]
pub struct Config {
pub:
	name       string
	output_dir string = os.vtmp_dir()
	vflags     []string
}

// w builds `cmd/wlang.v` and returns the absolute path of the produced executable
pub fn w(config Config) !string {
	if config.name == '' {
		return error('`${@MOD}.${@FN}` requires a non-empty `name`')
	}
	if !os.is_dir(config.output_dir) {
		return error('`${@MOD}.${@FN}` requires `output_dir` to be an existing directory, got: "${config.output_dir}"')
	}

	v_exe := vxt.vexe()
	if v_exe == '' {
		return error('`${@MOD}.${@FN}` requires the `v` compiler to be installed and executable')
	}

	w_bin := os.join_path(config.output_dir, config.name)
	mut parts := [v_exe]
	parts << config.vflags
	parts << ['"${c_w_source}"', '-o', '"${w_bin}"']
	cmd := parts.join(' ')
	res := os.execute(cmd)
	if res.exit_code != 0 {
		return error('`${@MOD}.${@FN}` failed with `${cmd}`:\n${res.output}')
	}
	return w_bin
}
