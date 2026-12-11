// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import hash.fnv1a
$import w
$import w.util.jobs

// Toolchain represents a C toolchain in code
pub struct Toolchain {
	cc           string // C compiler
	cxx          string // C++ compiler
	ar           string // archiver of static libraries
	kind         CCompiler
	flags        []string // all compiler and linker flags etc. (e.g. `--target=<triple>` of a cross compiling `clang`)
	sysroot      string // root of headers and libraries of the target, empty = use host
	version      string // compiler version (part of cache key), `--version` of `cc` if empty
	target_os    string // OS of output, host OS if empty
	builtin_libs []string // libraries of C library left out of links, without `-l` (e.g. `c` on Windows, `pthread` on Android)
	prod_cflags  []string // optimization flags of `-prod` build
}

// host_toolchain returns the C toolchain of the host for `-cc` value `cc` and OS `target_os`.
// host OS is assumed if `target_os` if empty.
pub fn host_toolchain(cc string, cc_kind CCKind, target_os string, a mem.Allocator) !Toolchain {
	argv := cc_command(cc, cc_kind, a)!
	compiler := argv[0]
	flags := []string{@allocator: a}
	for i in 1..argv.len {
		flags << argv[i]
	}
	kind := determine_cc(compiler, a)
	return Toolchain{
		cc:           compiler
		cxx:          if kind == .clang { 'clang++' } else { 'c++' }
		ar:           'ar'
		kind:         kind
		flags:        flags
		target_os:    target_os
		// Windows C runtime is always linked, no `libc` to link
		builtin_libs: if target_os == w.c_os_windows || (target_os == '' && os.user_os() == w.c_os_windows) { ['c'] } else { []string{} }
		prod_cflags:  prod_cflags(kind, target_os, a)
	}
}

// compiler_version returns the first line of `<cc> --version`, or empty string.
pub fn compiler_version(cc string, a mem.Allocator) string {
	res := os.execute('${os.quoted_path(cc, a)} --version'@(a), a)
	if res.exit_code != 0 {
		return ''
	}
	lines := res.output.split_into_lines(a)
	return if lines.len > 0 { lines[0] } else { '' }
}

pub enum OutputKind {
	executable
	shared // `-shared` library
}

// CBuild represents the structure of a W C program build (for one arch).
pub struct CBuild {
	toolchain   Toolchain
	arch        string // arch name in messages and cache paths
	c_name      string // base name of C files of `program`
	program     []string // C source of the program (several parts can/will be compiled in parallel)
	sources     []string // extra/more `.c` files
	cflags      []string // compile flags for all compiles *besides* the ones of `toolchain`
	objects     []string // objects and static libraries linked in
	link_flags  []string // linker flags after the objects
	kind        OutputKind
	output_name string // file name of output (`libapp.so`, `app`)
	output_dir  string // directory of output if `cache_dir` is empty, `work_dir` if empty
	work_dir    string // directory of C files, and of objects if `cache_dir` is empty
	cache_dir   string // cache directory for objects, empty for no caching
}

pub struct CJobs {
	compiles []jobs.Job
	link     jobs.Job
	output   string // linker phase output
	deps     []string // cached objects compiled by `compiles`
}

// Program represents a transpiled W program, see `cgen.CResult.program`.
pub struct Program {
	source    string // full C source
	parts     []string // same program as C files compiled separately (in parallel) and linked, empty if just one
	flags     Flags // `$c` blocks (`$flag`) flags
	backtrace bool // `-backtrace`
}

@[params]
pub struct ProgramConfig {
	kind      OutputKind
	prod      bool
	lib_name  string // file name of a `.shared` output, for its soname
	flags     Flags // flags of target and user (`-cflags`, `-ldflags`)
	allocator mem.Allocator
}

// program_build returns a C build `CBuild` result of the transpiled W program `p` via toolchain `tc`.
pub fn program_build(p Program, tc &Toolchain, config ProgramConfig) CBuild {
	a := __pick_allocator(config.allocator, context.@allocator)
	target_os := if tc.target_os == '' { os.user_os() } else { tc.target_os }
	cflags := []string{@allocator: a}
	link := []string{@allocator: a}
	if tc.kind == .gcc {
		// gcc < 5 defaults to C89, which has no `for (int i = 0; ...)`
		cflags << '-std=gnu11'
	}
	if config.prod {
		for f in tc.prod_cflags {
			cflags << f
			// `-flto` objects are only optimized if the link has the flags too
			link << f
		}
		cflags << '-DNDEBUG'
	}
	if target_os == w.c_os_windows && tc.kind == .gcc {
		// NOTE: MinGW `ld` writes link timestamp into PE header - so to try and keep builds byte identical we disable them here
		link << '-Wl,--no-insert-timestamp'
	}
	if p.backtrace {
		if tc.kind == .tcc {
			cflags << '-bt'
			link << '-bt'
		} else {
			link << '-rdynamic'
		}
	}
	if config.kind == .shared {
		cflags << '-fPIC'
		if target_os == w.c_os_macos || target_os == w.c_os_ios {
			link << '-dynamiclib'
			link << '-Wl,-install_name,@rpath/${config.lib_name}'@(a)
		} else {
			link << '-shared'
			if target_os != w.c_os_windows {
				link << '-Wl,-soname,${config.lib_name}'@(a)
			}
		}
	}
	flags := make_flags(a)
	// toolchain with own sysroot does not use headers of the host added by any `$c` blocks
	for dir in p.flags.include_dirs {
		if tc.sysroot == '' || !is_host_include_dir(dir) {
			flags.include_dirs << dir
		}
	}
	program_flags := Flags{
		...p.flags
		include_dirs: []string{}
	}
	flags.merge(&program_flags)
	flags.merge(&config.flags)
	for arg in flags.compile_args(a) {
		cflags << arg
	}
	for arg in flags.link_args(tc.builtin_libs, a) {
		link << arg
	}
	program := []string{@allocator: a}
	if p.parts.len > 1 && tc.kind == .tcc && !config.prod {
		for part in p.parts {
			program << part
		}
	} else {
		program << p.source
	}
	return CBuild{
		toolchain:  *tc
		program:    program
		sources:    flags.sources
		cflags:     cflags
		link_flags: link
		kind:       config.kind
	}
}

// c_jobs returns the jobs compiling and linking `b`.
pub fn c_jobs(b &CBuild, a mem.Allocator) !CJobs {
	tc := &b.toolchain
	cflags := []string{@allocator: a}
	for f in tc.flags {
		cflags << f
	}
	for f in b.cflags {
		cflags << f
	}
	os.mkdir_all(b.work_dir, allocator: a)!
	c_name := if b.c_name != '' { b.c_name } else { b.output_name }
	program_files := []string{@allocator: a}
	for i, part in b.program {
		name := if b.program.len == 1 { '${c_name}.c'@(a) } else { '${c_name}_${i}.c'@(a) }
		path := os.join_path_single(b.work_dir, name, a)
		os.write_file(path, part, a)!
		program_files << path
	}
	output_dir := if b.output_dir != '' { b.output_dir } else { b.work_dir }
	if b.cache_dir == '' && b.program.len == 1 {
		output := os.join_path_single(output_dir, b.output_name, a)
		args := []string{@allocator: a}
		args << tc.cc
		for f in cflags {
			args << f
		}
		args << program_files[0]
		for src in b.sources {
			args << src
		}
		for obj in b.objects {
			args << obj
		}
		args << '-o'
		args << output
		for f in b.link_flags {
			args << f
		}
		compiles := []jobs.Job{@allocator: a}
		compiles << jobs.Job{
			args: args
		}
		return CJobs{
			compiles: compiles
			output:   output
		}
	}
	is_cached := b.cache_dir != ''
	obj_dir := if is_cached {
		os.join_path_single(b.cache_dir, 'obj', a)
	} else {
		os.join_path_single(b.work_dir, 'obj', a)
	}
	os.mkdir_all(obj_dir, allocator: a)!
	version := if !is_cached || tc.version != '' { tc.version } else { compiler_version(tc.cc, a) }
	compiler_id := '${tc.cc}\x00${version}\x00${cflags.join('\x00', a)}'@(a)
	cj := CJobs{
		compiles: []jobs.Job{@allocator: a}
		deps:     []string{@allocator: a}
	}
	objects := []string{@allocator: a}
	for i, path in program_files {
		key := fnv1a.sum64_string('${b.program[i]}\x00${compiler_id}'@(a)).hex(a)
		cj.add_object(tc, cflags, path, os.join_path(obj_dir, key, '${c_name}.o'@(a), a), is_cached, &objects, a)
	}
	for src in b.sources {
		text := os.read_file(src, a) or { return error('could not read C source "${src}" of a `\$c` block: ${err.msg()}'@error) }
		key := fnv1a.sum64_string('${src}\x00${text}\x00${compiler_id}'@(a)).hex(a)
		cj.add_object(tc, cflags, src, os.join_path(obj_dir, key, '${os.file_name(src, a).all_before_last('.', a)}.o'@(a), a), is_cached, &objects, a)
	}
	link := []string{@allocator: a}
	link << tc.cc
	// `-pthread`, `-fsanitize=...`, `-L`/`-l` given by `-cflags` and others also apply to the link
	for f in cflags {
		link << f
	}
	for obj in objects {
		link << obj
	}
	contents := []string{@allocator: a}
	for obj in b.objects {
		link << obj
		contents << fnv1a.sum64(os.read_bytes(obj, a) or { []u8{} }).hex(a)
	}
	for f in b.link_flags {
		link << f
	}
	cj.output = if is_cached {
		key := fnv1a.sum64_string('${link.join('\x00', a)}\x00${contents.join('\x00', a)}'@(a)).hex(a)
		os.join_path(b.cache_dir, 'out', b.arch, key, b.output_name, a)
	} else {
		os.join_path_single(output_dir, b.output_name, a)
	}

	if is_cached && cj.compiles.len == 0 && os.is_file(cj.output, a) {
		mark_used(os.dir(cj.output, a), a)
		return cj
	}
	os.mkdir_all(os.dir(cj.output, a), allocator: a)!

	os.rm(cj.output, a) or {}
	link << '-o'
	link << cj.output
	cj.link = jobs.Job{
		args: link
	}
	return cj
}

fn (cj &CJobs) add_object(tc &Toolchain, cflags []string, src string, obj string, is_cached bool, objects &[]string, a mem.Allocator) {
	objects << obj
	has_deps := is_cached && tc.kind in [.gcc, .clang, .zig_cc, .tcc]
	if has_deps && is_object_cached(obj, a) {
		return
	}

	os.rm('${obj}.deps'@(a), a) or {}
	os.mkdir_all(os.dir(obj, a), allocator: a) or {}
	args := []string{@allocator: a}
	args << tc.cc
	for f in cflags {
		args << f
	}
	if has_deps {
		args << '-MMD'
		args << '-MF'
		args << '${obj}.d'@(a)
		cj.deps << obj
	}
	args << '-c'
	args << src
	args << '-o'
	args << obj
	cj.compiles << jobs.Job{
		args: args
	}
}

// is_object_cached returns `true` if `obj` exists and header hashes are unchanged.
pub fn is_object_cached(obj string, a mem.Allocator) bool {
	if !os.is_file(obj, a) {
		return false
	}
	lines := os.read_lines('${obj}.deps'@(a), a) or { return false }
	for line in lines {
		path := line.all_before('\t', a)
		if line_of_dep(path, a) != line {
			return false
		}
	}
	mark_used(os.dir(obj, a), a)
	return true
}

// mark_used marks the cache entry `dir` as used.
pub fn mark_used(dir string, a mem.Allocator) {
	os.write_file(os.join_path_single(dir, '.used', a), '', a) or {}
}

fn line_of_dep(path string, a mem.Allocator) string {
	text := os.read_file(path, a) or { '' }
	return '${path}\t${fnv1a.sum64_string(text).hex(a)}'@(a)
}

// save_deps saves headers compiled for `obj` listed in `-MMD` dependency file `<obj>.d`.
pub fn save_deps(obj string, a mem.Allocator) ! {
	text := os.read_file('${obj}.d'@(a), a)!
	// `<obj>: <src> <header> \` lines, a blank in a path is `\ `
	body := text.all_after(': ', a).replace('\\\n', ' ', a).replace('\\ ', '\x01', a)
	lines := []string{@allocator: a}
	for i, field in body.fields(a) {
		if i > 0 {
			lines << line_of_dep(field.replace('\x01', ' ', a), a)
		}
	}
	os.write_file('${obj}.deps'@(a), lines.join('\n', a), a)!
}

@[params]
pub struct RunConfig {
	parallel  bool = true
	show_cc   bool // print C compiler commands
	allocator mem.Allocator
}

// run_c_jobs runs compiles of `all` then their linker phase.
pub fn run_c_jobs(all []CJobs, config RunConfig) ! {
	a := __pick_allocator(config.allocator, context.@allocator)
	compiles := []jobs.Job{@allocator: a}
	links := []jobs.Job{@allocator: a}
	for j in all {
		for c in j.compiles {
			compiles << c
		}
		if j.link.args.len > 0 {
			links << j.link
		}
	}
	run_cc_jobs(compiles, config)!
	for j in all {
		for obj in j.deps {
			save_deps(obj, a)!
		}
	}
	run_cc_jobs(links, config)!
}

fn run_cc_jobs(all []jobs.Job, config RunConfig) ! {
	a := __pick_allocator(config.allocator, context.@allocator)
	for job in all {
		$if @d.trace_cc {
			eprintln('cc: ${job.args.join(' ', a)}')
		}
		if config.show_cc {
			println('> C compiler cmd: ${job.args.join(' ', a)}')
		}
	}
	results := jobs.run(all, jobs: if config.parallel { 0 } else { 1 }, allocator: a)
	for i, res in results {
		if res.exit_code != 0 {
			return error('C compilation failed:\n${res.output}\n--- command ---\n${all[i].args.join(' ', a)}'@error)
		}
	}
}

// is_host_include_dir returns `true` for include dirs of the host system that leaks from `$c` blocks into cross builds.
pub fn is_host_include_dir(dir string) bool {
	return dir.contains('/usr/') || dir.starts_with('/opt/homebrew') || dir.starts_with('/opt/local')
}
