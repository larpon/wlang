// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module cgen

import os
import w
import w.target

const c_compilers = ['tcc', 'cc']
const c_prod_compilers = ['gcc', 'clang', 'cc']

pub const target_oses = [w.c_os_linux, w.c_os_windows, w.c_os_macos, w.c_os_freebsd, w.c_os_openbsd,
	w.c_os_android, w.c_os_wasm32_emcc]

// BuildConfig configures the C compile of a transpiled `CResult`.
@[params]
pub struct BuildConfig {
pub:
	base      string = 'w_program' // (base) name of the used `*.c` file and binary
	cc        string   // explicitly set C compiler (`gcc`, `zig cc` ...)
	cflags    []string // C compiler flags
	ldflags   []string // linker flags
	reuse     bool
	prod      bool
	target_os string // `--os=<target_os>`, empty for host compiles
}

pub enum CCompiler {
	unknown
	gcc
	clang
	zig_cc
	tcc
	icc
	msvc
	emcc
}

pub fn determine_cc(cc_exe string) CCompiler {
	if kind := cc_family_by_name(os.file_name(cc_exe)) {
		return kind
	}
	if kind := cc_family_by_name(os.file_name(os.real_path(cc_exe))) {
		return kind
	}
	ver := os.execute('${os.quoted_path(cc_exe)} --version').output
	if ver.contains('Free Software Foundation') {
		return .gcc
	}
	if ver.contains('clang version') {
		return .clang
	}
	return .unknown
}

fn cc_family_by_name(name string) ?CCompiler {
	n := name.to_lower()
	return match true {
		n.contains('tcc') || n.contains('tinyc') { .tcc }
		n.contains('emcc') { .emcc }
		n.contains('zig') { .zig_cc }
		n.contains('clang') { .clang }
		n.contains('gcc') || n.contains('g++') { .gcc }
		n.contains('icc') || n.contains('icx') { .icc }
		n.contains('msvc') || n == 'cl' || n == 'cl.exe' { .msvc }
		else { none }
	}
}

pub fn prod_cflags(cc CCompiler, target_os string) []string {
	return match cc {
		.gcc {
			// gcc newer than 10.2 miscompiles `-O3 -flto` code unless strict aliasing is off
			['-O3', '-flto', '-fno-strict-aliasing']
		}
		.clang, .zig_cc {
			if target_os == w.c_os_windows {
				['-O3']
			} else {
				['-O3', '-flto']
			}
		}
		.icc {
			['-Ofast']
		}
		.tcc {
			// tcc does not optimize
			[]string{}
		}
		.msvc, .emcc, .unknown {
			['-O2']
		}
	}
}

pub fn cc_command(cc string, prod bool) ![]string {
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
	candidates := if prod { c_prod_compilers } else { c_compilers }
	for candidate in candidates {
		if exe := os.find_abs_path_of_executable(candidate) {
			return [exe]
		}
	}
	return error('no C compiler found (looked for ${candidates.join(', ')})')
}

// build writes the C source of `res` to a work directory, compiles it and returns the path to the binary.
pub fn build(res CResult, config BuildConfig) !string {
	work := os.join_path(os.temp_dir(), 'w-cgen')
	os.mkdir_all(work) or {}

	target_os := if config.target_os == '' { os.user_os() } else { config.target_os }
	exe_ext := match target_os {
		w.c_os_windows { '.exe' }
		w.c_os_wasm32_emcc { '.js' }
		else { '' }
	}
	final_bin := os.join_path(work, config.base + exe_ext)
	if config.reuse && os.exists(final_bin) {
		return final_bin
	}
	// NOTE: use PID to avoid any parallel access issues
	pid := os.getpid().str()
	c_path := os.join_path(work, '${config.base}_${pid}.c')
	bin_path := os.join_path(work, '${config.base}_${pid}${exe_ext}')
	os.write_file(c_path, res.source)!
	mut cmd := cc_command(config.cc, config.prod)!
	cc_exe := cmd[0]
	cmd << [c_path, '-o', bin_path]
	cc_family := determine_cc(cc_exe)
	if cc_family == .gcc {
		// gcc < 5 defaults to C89, which has no `for (int i = 0; ...)`
		cmd << '-std=gnu11'
	}
	if config.prod {
		cmd << prod_cflags(cc_family, target_os)
		cmd << '-DNDEBUG'
	}
	if res.backtrace {
		cmd << if cc_family == .tcc { '-bt' } else { '-rdynamic' }
	}
	cmd << res.cflags
	cmd << config.cflags
	for f in res.ldflags {
		// Windows C runtime is always linked, no `libc` to link
		if target_os == w.c_os_windows && f == '-lc' {
			continue
		}
		cmd << f
	}
	cmd << config.ldflags
	$if trace_cc ? {
		eprintln('cc: ${cmd.join(' ')}')
	}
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

// is_cross_os returns `true` if `target_os` is set and differs from the OS this compiler runs on.
pub fn is_cross_os(target_os string) bool {
	return target_os != '' && target_os != os.user_os()
}

// is_cross_arch returns `true` if `target_arch` differs from architecture of this compiler runs on.
pub fn is_cross_arch(target_arch string) bool {
	return target_arch != '' && target_arch != target.host_arch()
}
