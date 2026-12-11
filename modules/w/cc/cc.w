// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w

// `w.cc` aims to be a central place for running C compilers for host and cross builds.
// DEVELOPER NOTE: Passing in a custom C compiler should *always* be an option

$load './flags.w'
$load './toolchain.w'

pub enum CCKind {
	any
	prod
	asan
}

c_prod_compilers :: [3]string{'gcc', 'clang', 'cc'}
c_any_compilers :: [4]string{'tcc', 'gcc', 'clang', 'cc'}
c_asan_compilers :: [2]string{'gcc', 'clang'}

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
	probe_arena := mem.make_arena(grow: true)
	defer {
		probe_arena.free()
	}
	probe_allocator := probe_arena.allocator()
	if kind := cc_family_by_name(os.file_name(cc_exe, probe_allocator), probe_allocator) {
		return kind
	}
	if kind := cc_family_by_name(os.file_name(os.real_path(cc_exe, probe_allocator), probe_allocator), probe_allocator) {
		return kind
	}
	ver := os.execute('${os.quoted_path(cc_exe, probe_allocator)} --version'@(probe_allocator), probe_allocator).output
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

// cc_command returns the absolute, shell sanitized, path of `cc` if `cc` is not empty.
// cc_command will attempt to resolve a C compiler automatically from `kind` if `cc` is empty.
// cc_command is useful for locating both specific and any C compiler on the host OS.
// NOTE: cc_command supports `cc` to be in multiple parts like, for example, `zig cc`
// NOTE: cc_command can be slower in some cases where it needs to check for certain compiler features before returning
pub fn cc_command(cc string, kind CCKind, al mem.Allocator) ![]string {
	if cc != '' {
		// NOTE: `cc` may be `zig cc` or a quoted path with blanks
		words_arena := mem.make_arena(grow: true)
		defer {
			words_arena.free()
		}
		fields :: os.shell_words(cc, allocator: words_arena.allocator())
		if fields.len == 0 {
			return error('no C compiler in -cc "${cc}"'@error)
		}
		exe := os.find_abs_path_of_executable(fields[0], al) or {
			return error('C compiler "${fields[0]}" not found (from -cc "${cc}")'@error)
		}
		argv := []string{cap: fields.len, @allocator: al}
		argv << exe
		for i in 1..fields.len {
			argv << fields[i].clone(al)
		}
		return argv
	}
	match kind {
		.prod {
			for candidate in c_prod_compilers {
				exe :: os.find_abs_path_of_executable(candidate, al) or { continue }
				argv := []string{cap: 1, @allocator: al}
				argv << exe
				return argv
			}
			return error('no C compiler found (looked for ${c_prod_compilers})'@error)
		}
		.any {
			for candidate in c_any_compilers {
				exe :: os.find_abs_path_of_executable(candidate, al) or { continue }
				argv := []string{cap: 1, @allocator: al}
				argv << exe
				return argv
			}
			return error('no C compiler found (looked for ${c_any_compilers})'@error)
		}
		.asan {
			for candidate in c_asan_compilers {
				exe :: os.find_abs_path_of_executable(candidate, al) or { continue }
				if is_asan_working(exe, al) {
					argv := []string{cap: 1, @allocator: al}
					argv << exe
					return argv
				}
			}
			return error('no C compiler with AddressSanitizer/LeakSanitizer found (looked for ${c_asan_compilers})'@error)
		}
	}
}

fn is_asan_working(exe string, al mem.Allocator) bool {
	src :: os.join_path(os.w_tmp_dir(al), 'w_asan_probe_${os.getpid()}.c'@(al), al)
	os.write_file(src, 'int main(){volatile char* p=(char*)__builtin_malloc(8); if(p)p[0]=1; return 0;}', al) or {
		return false
	}
	bin :: '${src}.bin'@(al)
	defer {
		os.rm(src, al) or {}
		os.rm(bin, al) or {}
	}
	cmd :: '${os.quoted_path(exe, al)} -fsanitize=address,leak -g ${os.quoted_path(src, al)} -o ${os.quoted_path(bin, al)}'@(al)
	if os.execute(cmd, al).exit_code != 0 {
		return false
	}
	return os.execute(os.quoted_path(bin, al), al).output.contains('LeakSanitizer')
}
