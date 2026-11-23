// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w

// `w.cc` aims to be a central place for running C compilers for host and cross builds.

$load './flags.w'
$load './toolchain.w'

c_compilers :: [2]string{'tcc', 'cc'}
c_prod_compilers :: [3]string{'gcc', 'clang', 'cc'}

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

pub fn determine_cc(cc_exe string, al mem.Allocator) CCompiler {
	if kind := cc_family_by_name(os.file_name(cc_exe, al), al) {
		return kind
	}
	if kind := cc_family_by_name(os.file_name(os.real_path(cc_exe, al), al), al) {
		return kind
	}
	ver := os.execute('${os.quoted_path(cc_exe, al)} --version'@(al), al).output
	if ver.contains('Free Software Foundation') {
		return .gcc
	}
	if ver.contains('clang version') {
		return .clang
	}
	return .unknown
}

fn cc_family_by_name(name string, al mem.Allocator) ?CCompiler {
	n := name.to_lower(al)
	if n.contains('tcc') || n.contains('tinyc') {
		return .tcc
	}
	if n.contains('emcc') {
		return .emcc
	}
	if n.contains('zig') {
		return .zig_cc
	}
	if n.contains('clang') {
		return .clang
	}
	if n.contains('gcc') || n.contains('g++') {
		return .gcc
	}
	if n.contains('icc') || n.contains('icx') {
		return .icc
	}
	if n.contains('msvc') || n == 'cl' || n == 'cl.exe' {
		return .msvc
	}
	return none
}

pub fn prod_cflags(cc CCompiler, target_os string, al mem.Allocator) []string {
	out := []string{cap: 3, @allocator: al}
	match cc {
		.gcc {
			// TODO: gcc newer than 10.2 miscompiles `-O3 -flto` code unless `-fno-strict-aliasing` is passed??
			out << '-O3'
			out << '-flto'
			out << '-fno-strict-aliasing'
		}
		.clang, .zig_cc {
			out << '-O3'
			if target_os != w.c_os_windows {
				out << '-flto'
			}
		}
		.icc {
			out << '-Ofast'
		}
		.tcc {
			// tcc does not inline/optimize
		}
		.msvc, .emcc, .unknown {
			out << '-O2'
		}
	}
	return out
}

pub fn cc_command(cc string, prod bool, al mem.Allocator) ![]string {
	if cc != '' {
		// NOTE: `cc` may be `zig cc` or a quoted path with blanks
		fields :: os.shell_words(cc, allocator: al)
		if fields.len == 0 {
			return error('no C compiler in -cc "${cc}"'@error)
		}
		exe := os.find_abs_path_of_executable(fields[0], al) or {
			return error('C compiler "${fields[0]}" not found (from -cc "${cc}")'@error)
		}
		argv := []string{cap: fields.len, @allocator: al}
		argv << exe
		for i in 1..fields.len {
			argv << fields[i]
		}
		return argv
	}
	if prod {
		for candidate in c_prod_compilers {
			exe := os.find_abs_path_of_executable(candidate, al) or { continue }
			argv := []string{cap: 1, @allocator: al}
			argv << exe
			return argv
		}
		return error('no C compiler found (looked for gcc, clang, cc)'@error)
	}
	for candidate in c_compilers {
		exe :: os.find_abs_path_of_executable(candidate, al) or { continue }
		argv := []string{cap: 1, @allocator: al}
		argv << exe
		return argv
	}
	return error('no C compiler found (looked for tcc, cc)'@error)
}
