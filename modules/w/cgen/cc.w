// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import strings
$import time
$import w
$import w.target

c_compilers :: [2]string{'tcc', 'cc'}
c_prod_compilers :: [3]string{'gcc', 'clang', 'cc'}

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
	cflags    []string // C compiler flags
	ldflags   []string // linker flags
	show_cc   bool // print the C compiler commands (`-show-cc`)
	reuse     bool
	prod      bool
	target_os string // `-os <target_os>`, empty for host compiles
	lib_name  string // `-shared` library file name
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
			// NOTE: tcc does not inline/optimize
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
		fields :: cc.trim_space(al).split(' ', al)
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

// cc_flags returns the C compiler and linker flags of `r` (empty `target_os` == host OS).
pub fn (r CResult) cc_flags(cflags []string, ldflags []string, target_os string, al mem.Allocator) []string {
	is_windows :: if target_os == '' { os.user_os() == w.c_os_windows } else { target_os == w.c_os_windows }
	out := []string{cap: r.cflags.len + cflags.len + r.ldflags.len + ldflags.len, @allocator: al}
	for group in [4][]string{r.cflags, cflags, r.ldflags, ldflags} {
		for f in group {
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
	os.mkdir_all(pid_dir) or {}
	c_path := os.join_path(pid_dir, '${config.base}.c'@(al), al)
	bin_path := os.join_path(work, '${config.base}_${pid}${exe_ext}'@(al), al)
	os.write_file(c_path, res.source, al)!
	// TODO: currently dynamic library output needs a `-prod` compiler (e.g. gcc, clang) because `tcc` does not support
	// `PT_GNU_STACK` so, for example, glibc 2.41+ refuse to `dlopen` dynamic libs *without* this section :(
	cmd := cc_command(config.cc, config.prod || config.lib_name != '', al)!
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
		for f in prod_cflags(cc_family, target_os, al) {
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
	if config.lib_name != '' {
		cmd << '-fPIC'
		if target_os == w.c_os_macos || target_os == w.c_os_ios {
			cmd << '-dynamiclib'
			cmd << '-Wl,-install_name,@rpath/${config.lib_name}'@(al)
		} else {
			cmd << '-shared'
			if target_os != w.c_os_windows {
				cmd << '-Wl,-soname,${config.lib_name}'@(al)
			}
		}
	}
	for f in res.cc_flags(config.cflags, config.ldflags, target_os, al) {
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
	if res.parts.len > 1 && cc_family == .tcc && !config.prod {
		// compile parts in parallel, then link
		build_parts(res, cmd, c_path, bin_path, pid_dir, config.show_cc, al)!
	} else {
		if config.show_cc {
			println('> C compiler cmd: ${cmd_s}')
		}
		comp :: os.execute(cmd_s, al)
		if comp.exit_code != 0 {
			return error('C compilation failed:\n${comp.output}\n--- command ---\n${cmd_s}'@error)
		}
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

// is_split_build returns `true` if `build` compiles in parallel with C compiler `cc`.
// Disabled with `-no-parallel` (`is_parallel` false) or a compiler built with `-d no_parallel`.
pub fn is_split_build(cc string, prod bool, is_parallel bool, al mem.Allocator) bool {
	$if @d.no_parallel {
		return false
	}
	if prod || !is_parallel {
		return false
	}
	cmd :: cc_command(cc, prod, al) or { return false }
	return determine_cc(cmd[0], al) == .tcc
}

// is_cross_os returns `true` if `target_os` is set and differs from the OS this compiler runs on.
pub fn is_cross_os(target_os string) bool {
	return target_os != '' && target_os != os.user_os()
}

// is_cross_arch returns `true` if `target_arch` is set and differs from the architecture this compiler runs on.
pub fn is_cross_arch(target_arch string) bool {
	return target_arch != '' && target_arch != target.host_arch()
}

fn build_parts(res CResult, cmd []string, c_path string, bin_path string, dir string, show_cc bool, al mem.Allocator) ! {
	$if @d.time_code {
		sw := time.new_stopwatch()
	}
	objs := []string{cap: res.parts.len, @allocator: al}
	part_cs := []string{cap: res.parts.len, @allocator: al}
	for i, part in res.parts {
		part_c := os.join_path(dir, 'part_${i}.c'@(al), al)
		os.write_file(part_c, part, al)!
		part_cs << part_c
		objs << os.join_path(dir, 'part_${i}.o'@(al), al)
	}

	procs := []&os.Process{cap: res.parts.len, @allocator: al}
	for i, part_c in part_cs {
		args := []string{@allocator: al}
		args << '-c'
		args << part_c
		args << '-o'
		args << objs[i]

		for j := 1; j < cmd.len; j++ {
			f := cmd[j]
			// `.c` files of `$flag .c` are compiled by the link command
			if f == c_path || f == bin_path || f == '-o' || f.starts_with('-l') || f.starts_with('-L') || f.starts_with('-Wl')
				|| f.ends_with('.c') || f == '-shared' || f == '-dynamiclib' {
				continue
			}
			args << f
		}
		if show_cc {
			println('> C compiler cmd: ${cmd[0]} ${args.join(' ', al)}')
		}
		pr := os.new_process(cmd[0], al)
		pr.set_args(args)
		pr.set_redirect_stdio()
		pr.run()
		procs << pr
	}
	failed := ''
	for i, pr in procs {
		out :: compile_errors(pr, al)
		pr.wait()
		if pr.code != 0 && failed == '' {
			failed = 'C compilation of part ${i} failed:\n${out}'@(al)
		}
		pr.close()
		pr.free()
	}
	if failed != '' {
		rm_files(part_cs, objs, al)
		return error(failed)
	}
	$if @d.time_code {
		eprintln('* cc parts took ${sw.elapsed().microseconds()}us')
	}
	link := []string{@allocator: al}
	link << cmd[0]
	for o in objs {
		link << o
	}
	for j := 1; j < cmd.len; j++ {
		f :: cmd[j]
		if f == c_path {
			continue
		}
		link << f
	}
	link_s := link.join(' ', al)
	if show_cc {
		println('> C compiler cmd: ${link_s}')
	}
	comp :: os.execute(link_s, al)
	$if @d.time_code {
		eprintln('* cc parts and link took ${sw.elapsed().microseconds()}us')
	}
	rm_files(part_cs, objs, al)
	if comp.exit_code != 0 {
		return error('C compilation failed:\n${comp.output}\n--- command ---\n${link_s}'@error)
	}
}

// compile_errors returns the stderr output of `pr`.
fn compile_errors(pr &os.Process, al mem.Allocator) string {
	errs := strings.new_builder(256, al)
	for pr.is_alive() {
		is_idle := true
		if out := pr.pipe_read(.stdout, al) {
			al.free(out.str)
			is_idle = false
		}
		if err_out := pr.pipe_read(.stderr, al) {
			errs.write_string(err_out)
			al.free(err_out.str)
			is_idle = false
		}
		if is_idle {
			time.sleep(time.millisecond)
		}
	}
	out_rest :: pr.stdout_slurp(al)
	al.free(out_rest.str)
	err_rest := pr.stderr_slurp(al)
	errs.write_string(err_rest)
	al.free(err_rest.str)
	res :: errs.clone(al)
	errs.free()
	return res
}

fn rm_files(paths []string, more_paths []string, al mem.Allocator) {
	for path in paths {
		os.rm(path, al) or {}
	}
	for path in more_paths {
		os.rm(path, al) or {}
	}
}
