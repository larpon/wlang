// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import strings
$import w
$import w.target

c_compilers :: [2]string{'tcc', 'cc'}
c_prod_compilers :: [3]string{'gcc', 'clang', 'cc'}

pub target_oses :: [7]string{
	w.c_os_linux,
	w.c_os_windows,
	w.c_os_macos,
	w.c_os_freebsd,
	w.c_os_openbsd,
	w.c_os_android,
	w.c_os_wasm32_emcc,
}

// BuildConfig configures the C compile of a transpiled `CResult`.
@[params]
pub struct BuildConfig {
	base      string = 'w_program' // (base) name of the used `*.c` file and binary
	cc        string // explicitly set C compiler (`gcc`, `zig cc` ...)
	cflags    []string // C compiler flags
	ldflags   []string // linker flags
	reuse     bool
	prod      bool
	target_os string // `-os <target_os>`, empty for host compiles
	allocator mem.Allocator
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
			// gcc newer than 10.2 miscompiles `-O3 -flto` code unless strict aliasing is off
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
			// tcc does not optimize
		}
		.msvc, .emcc, .unknown {
			out << '-O2'
		}
	}
	return out
}

pub fn cc_command(cc string, prod bool, al mem.Allocator) ![]string {
	if cc != '' {
		// NOTE: `cc` may be `zig cc`
		fields := cc.trim_space(al).split(' ', al)
		exe := os.find_abs_path_of_executable(fields[0], al) or {
			return error('C compiler "${fields[0]}" not found (from -cc "${cc}")'@error)
		}
		argv := []string{cap: fields.len, @allocator: al}
		argv << exe
		for i, f in fields {
			if i > 0 && f != '' {
				argv << f
			}
		}
		return argv
	}
	if prod {
		for _, candidate in c_prod_compilers {
			exe := os.find_abs_path_of_executable(candidate, al) or { continue }
			argv := []string{cap: 1, @allocator: al}
			argv << exe
			return argv
		}
		return error('no C compiler found (looked for gcc, clang, cc)'@error)
	}
	for _, candidate in c_compilers {
		exe := os.find_abs_path_of_executable(candidate, al) or { continue }
		argv := []string{cap: 1, @allocator: al}
		argv << exe
		return argv
	}
	return error('no C compiler found (looked for tcc, cc)'@error)
}

// cc_flags returns the C compiler and linker flags of `r` (empty `target_os` == host OS).
pub fn (r CResult) cc_flags(cflags []string, ldflags []string, target_os string, al mem.Allocator) []string {
	is_windows := if target_os == '' { os.user_os() == w.c_os_windows } else { target_os == w.c_os_windows }
	out := []string{cap: r.cflags.len + cflags.len + r.ldflags.len + ldflags.len, @allocator: al}
	for _, group in [4][]string{r.cflags, cflags, r.ldflags, ldflags} {
		for _, f in group {
			// Windows C runtime is always linked, no `libc` to link
			if is_windows && f == '-lc' {
				continue
			}
			if f !in out {
				out << f
			}
		}
	}
	return out
}

// build writes the C source of `res` to a work directory, compiles it and returns the path to the binary.
pub fn build(res CResult, config BuildConfig) !string {
	al := config.allocator
	work := os.join_path(os.w_tmp_dir(al), 'w-cgen', al)
	os.mkdir_all(work) or {}

	target_os := if config.target_os == '' { os.user_os() } else { config.target_os }
	exe_ext := if target_os == w.c_os_windows {
		'.exe'
	} else if target_os == w.c_os_wasm32_emcc {
		'.js'
	} else {
		''
	}
	final_bin := os.join_path(work, '${config.base}${exe_ext}'@(al), al)
	if config.reuse && os.exists(final_bin, al) {
		return final_bin
	}
	// NOTE: use PID to avoid any parallel access issues
	pid := os.getpid()
	// NOTE: C file name ends up in the binary (e.g. a PE `.file` symbol) so we use PID in the directory name instead
	pid_dir := os.join_path(work, '${pid}'@(al), al)
	os.mkdir_all(pid_dir) or {}
	c_path := os.join_path(pid_dir, '${config.base}.c'@(al), al)
	bin_path := os.join_path(work, '${config.base}_${pid}${exe_ext}'@(al), al)
	os.write_file(c_path, res.source, al)!
	cmd := cc_command(config.cc, config.prod, al)!
	cc_exe := cmd[0]
	cmd << c_path
	cmd << '-o'
	cmd << bin_path
	cc_family := determine_cc(cc_exe, al)
	if cc_family == .gcc {
		// gcc < 5 defaults to C89, which has no `for (int i = 0; ...)`
		cmd << '-std=gnu11'
	}
	if config.prod {
		for _, f in prod_cflags(cc_family, target_os, al) {
			cmd << f
		}
		cmd << '-DNDEBUG'
	}
	if target_os == w.c_os_windows && cc_family == .gcc {
		// NOTE: MinGW `ld` writes link timestamp into PE header - so to try and keep builds byte identical we disable them here
		cmd << '-Wl,--no-insert-timestamp'
	}
	if res.backtrace {
		cmd << if cc_family == .tcc { '-bt' } else { '-rdynamic' }
	}
	for _, f in res.cc_flags(config.cflags, config.ldflags, target_os, al) {
		cmd << f
	}
	cmd_b := strings.new_builder(256, al)
	for i, part in cmd {
		if i > 0 {
			cmd_b.write_byte(` `)
		}
		cmd_b.write_string(part)
	}
	cmd_s := cmd_b.clone(al)
	$if @d.trace_cc {
		eprintln('cc: ${cmd_s}')
	}
	comp := os.execute(cmd_s, al)
	if comp.exit_code != 0 {
		return error('C compilation failed:\n${comp.output}\n--- command ---\n${cmd_s}'@error)
	}
	os.mv(c_path, os.join_path(work, '${config.base}.c'@(al), al), al) or {}
	os.rmdir(pid_dir, al) or {}
	if config.reuse {
		// `mv` is atomic, so parallel builds of the same content shouyld be race safe...
		os.mv(bin_path, final_bin, al) or { return final_bin }
		return final_bin
	}
	return bin_path
}

// is_cross_os returns `true` if `target_os` is set and differs from the OS this compiler runs on.
pub fn is_cross_os(target_os string) bool {
	return target_os != '' && target_os != os.user_os()
}

// is_cross_arch returns `true` if `target_arch` is set and differs from the architecture this compiler runs on.
pub fn is_cross_arch(target_arch string) bool {
	return target_arch != '' && target_arch != target.host_arch()
}
