// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import os

const c_compilers = ['tcc', 'cc']

// BuildConfig configures the C compile of a transpiled `CResult`.
@[params]
pub struct BuildConfig {
pub:
	base  string = 'w_program' // (base) name of the used `*.c` file and binary
	cc    string // explicitly set C compiler (`gcc`, `zig cc` ...)
	reuse bool
}

// cc_command returns the absolute path of C compiler to run.
pub fn cc_command(cc string) ![]string {
	if cc != '' {
		// NOTE: `cc` may be `zig cc`
		fields := cc.fields()
		exe := os.find_abs_path_of_executable(fields[0]) or {
			return error('C compiler "${fields[0]}" not found (from --cc="${cc}")')
		}
		mut argv := [exe]
		argv << fields[1..]
		return argv
	}
	for candidate in c_compilers {
		if exe := os.find_abs_path_of_executable(candidate) {
			return [exe]
		}
	}
	return error('no C compiler found (looked for ${c_compilers.join(', ')})')
}

// build writes the C source of `res` to a work directory, compiles it and returns the path to the binary.
pub fn build(res CResult, config BuildConfig) !string {
	work := os.join_path(os.temp_dir(), 'w-cgen')
	os.mkdir_all(work) or {}

	final_bin := os.join_path(work, config.base)
	if config.reuse && os.exists(final_bin) {
		return final_bin
	}
	// NOTE: use PID to avoid any parallel access issues
	pid := os.getpid().str()
	c_path := os.join_path(work, '${config.base}_${pid}.c')
	bin_path := os.join_path(work, '${config.base}_${pid}')
	os.write_file(c_path, res.source)!
	mut cmd := cc_command(config.cc)!
	cmd << [c_path, '-o', bin_path]
	cmd << res.cflags
	cmd << res.ldflags
	comp := os.execute(cmd.join(' '))
	if comp.exit_code != 0 {
		return error('C compilation failed:\n${comp.output}\n--- command ---\n${cmd.join(' ')}')
	}
	os.mv(c_path, os.join_path(work, config.base + '.c')) or {}
	if config.reuse {
		// `mv` is atomic, so parallel builds of the same content shouyld be race safe...
		os.mv(bin_path, final_bin) or { return final_bin }
		return final_bin
	}
	return bin_path
}
