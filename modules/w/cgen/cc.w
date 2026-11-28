// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.cc
$import w.target

pub target_oses :: [8]string{
	w.c_os_linux,
	w.c_os_windows,
	w.c_os_macos,
	w.c_os_freebsd,
	w.c_os_openbsd,
	w.c_os_android,
	w.c_os_ios,
	w.c_os_wasm32_emcc,
}

// BuildConfig configures the C compile of a transpiled `CResult`.
@[params]
pub struct BuildConfig {
	base      string = 'w_program' // (base) name of the used `*.c` file and binary
	cc        string // explicitly set C compiler (`gcc`, `zig cc` ...)
	flags     cc.Flags // user compile flags (see `cc.parse_flags`)
	show_cc   bool // print the C compiler commands (`-show-cc`)
	reuse     bool
	prod      bool
	target_os string // `-os <target_os>`, empty for host compiles
	lib_name  string // `-shared` library file name
	output    string // path of the binary, `''` builds in the work directory
	allocator mem.Allocator
}

// cc_flags returns the C compiler and linker arguments of `r` and the flags of the user `user` (empty `target_os` == host OS).
pub fn (r CResult) cc_flags(user &cc.Flags, target_os string, al mem.Allocator) []string {
	is_windows :: if target_os == '' { os.user_os() == w.c_os_windows } else { target_os == w.c_os_windows }
	flags := r.flags.clone(al)
	flags.merge(user)
	out := flags.compile_args(al)
	for src in flags.sources {
		out << src
	}
	// Windows C runtime is always linked, no `libc` to link
	for arg in flags.link_args(if is_windows { ['c'] } else { []string{} }, al) {
		out << arg
	}
	return out
}

// program returns the C program of `r` built by `cc.program_build`.
pub fn (r &CResult) program() cc.Program {
	return cc.Program{
		source:    r.source
		parts:     r.parts
		flags:     r.flags
		backtrace: r.backtrace
	}
}

// build writes the C source of `res` to a work directory, compiles it and returns the path to the binary.
pub fn build(res CResult, config BuildConfig) !string {
	al := config.allocator
	work := os.join_path(os.w_tmp_dir(al), 'w-cgen', al)
	os.mkdir_all(work) or {}

	target_os := if config.target_os == '' { os.user_os() } else { config.target_os }
	exe_ext :: if target_os == w.c_os_windows {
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
	pid :: os.getpid()
	// NOTE: C file name ends up in the binary (e.g. a PE `.file` symbol) so we use PID in the directory name instead
	pid_dir := os.join_path(work, '${pid}'@(al), al)
	// TODO: currently dynamic library output needs a `-prod` compiler (e.g. gcc, clang) because `tcc` does not support
	// `PT_GNU_STACK` so, for example, glibc 2.41+ refuse to `dlopen` dynamic libs *without* this section :(
	cc_kind :: if config.prod || config.lib_name != '' { cc.CCKind.prod } else { .any }
	tc := cc.host_toolchain(config.cc, cc_kind, config.target_os, al)!
	b := cc.program_build(res.program(), &tc,
		kind:      if config.lib_name != '' { .shared } else { .executable }
		prod:      config.prod
		lib_name:  config.lib_name
		flags:     config.flags
		allocator: al
	)
	b.c_name = config.base
	b.work_dir = pid_dir
	if config.output != '' {
		b.output_name = os.file_name(config.output, al)
		b.output_dir = os.real_path(os.dir(config.output, al), al)
	} else {
		b.output_name = '${config.base}_${pid}${exe_ext}'@(al)
		b.output_dir = work
	}
	cc_jobs := cc.c_jobs(&b, al)!
	cc.run_c_jobs([cc_jobs], show_cc: config.show_cc, allocator: al)!
	bin_path := cc_jobs.output
	if b.program.len == 1 {
		os.mv(os.join_path_single(pid_dir, '${config.base}.c'@(al), al), os.join_path(work, '${config.base}.c'@(al), al), al) or {}
	}
	os.rmdir_all(pid_dir, al) or {}
	if config.reuse {
		// `mv` is atomic, so parallel builds of the same content should be race safe
		os.mv(bin_path, final_bin, al) or { return final_bin }
		return final_bin
	}
	return bin_path
}

// is_split_build returns `true` if `build` compiles in parallel with the C compiler `compiler`.
// Disabled with `-no-parallel` (`is_parallel` false) or a compiler built with `-d no_parallel`.
pub fn is_split_build(compiler string, prod bool, is_parallel bool, al mem.Allocator) bool {
	$if @d.no_parallel {
		return false
	}
	if prod || !is_parallel {
		return false
	}
	cmd :: cc.cc_command(compiler, .any, al) or { return false }
	return cc.determine_cc(cmd[0], al) == .tcc
}

// is_cross_os returns `true` if `target_os` is set and differs from the OS this compiler runs on.
pub fn is_cross_os(target_os string) bool {
	return target_os != '' && target_os != os.user_os()
}

// is_cross_arch returns `true` if `target_arch` is set and differs from the architecture this compiler runs on.
pub fn is_cross_arch(target_arch string) bool {
	return target_arch != '' && target_arch != target.host_arch()
}
