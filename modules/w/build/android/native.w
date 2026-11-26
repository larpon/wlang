// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import hash.fnv1a
$import crypto.sha256
$import encoding.hex
$import archive.zip
$import w.build
$import w.build.android.ndk
$import w.cc

pub enum LibraryKind {
	static // `lib<name>.a`
	shared // `lib<name>.so`
}

pub enum SourceLang {
	c
	cpp
	asm // `.S` files, compiled with `clang`
}

pub enum ArmMode {
	thumb
	arm
}

// Source is a source file of a `Library`.
pub struct Source {
	path     string
	lang     SourceLang
	arm_mode ArmMode
	flags    []string // compiler flags of this source only
}

pub struct Exports {
	includes []string
	flags    []string
}

// CppConfig is the C++ standard library and the C++ features of the C++ sources of a `Library`.
pub struct CppConfig {
	stl      string = 'c++_static' // see `ndk.FlagConfig.stl`
	features []string = ['rtti', 'exceptions']
}

pub struct Library {
	name     string
	kind     LibraryKind
	sources  []Source
	includes []string // include dirs of all sources
	defines  []string // `-D` defines of all sources, without the `-D`
	flags    []string // compiler flags of all sources
	ld_flags []string // linker flags, used to link a `.shared` library and returned in `BuiltLib.ld_flags`
	exports  Exports
	deps     []Library // libraries built first, their exports apply to the sources
	cpp      CppConfig
}

// BuiltLib is a library built by `build_library`.
pub struct BuiltLib {
	name     string
	kind     LibraryKind
	path     string // the `lib<name>.a` or `lib<name>.so`
	exports  Exports // exports of the library and its deps
	libs     []string // static libraries of the deps, link them with a `.static` library
	ld_flags []string // linker flags of the library and its deps
}

// build_library builds `lib` and its deps for the arch of `req` into `cache_dir` and returns the built library.
// Objects and libraries are cached by the content of their sources and headers and all flags, see `cc.c_jobs`.
pub fn build_library(req &NativeRequest, lib &Library, cache_dir string, a mem.Allocator) !BuiltLib {
	deps := []BuiltLib{@allocator: a}
	for dep in lib.deps {
		deps << build_library(req, &dep, cache_dir, a)!
	}
	includes := []string{@allocator: a}
	for inc in lib.includes {
		includes << inc
	}
	common := []string{@allocator: a}
	for dep in deps {
		for inc in dep.exports.includes {
			includes << inc
		}
		for f in dep.exports.flags {
			common << f
		}
	}
	for f in lib.flags {
		common << f
	}
	for define in lib.defines {
		common << '-D${define}'@(a)
	}
	obj_dir := os.join_path(cache_dir, 'obj', req.arch, lib.name, a)
	os.mkdir_all(obj_dir, allocator: a)!
	objects := compile_objects(req, lib, common, includes, obj_dir, a)!
	has_cpp := false
	for src in lib.sources {
		if src.lang == .cpp {
			has_cpp = true
		}
	}

	exports := Exports{
		includes: []string{@allocator: a}
		flags:    []string{@allocator: a}
	}
	libs := []string{@allocator: a}
	ld_flags := []string{@allocator: a}
	for inc in lib.exports.includes {
		exports.includes << inc
	}
	for f in lib.exports.flags {
		exports.flags << f
	}
	for f in lib.ld_flags {
		ld_flags << f
	}
	for dep in deps {
		for inc in dep.exports.includes {
			exports.includes << inc
		}
		for f in dep.exports.flags {
			exports.flags << f
		}
		for f in dep.ld_flags {
			if f !in ld_flags {
				ld_flags << f
			}
		}
		for l in dep.libs {
			libs << l
		}
		if dep.kind == .static {
			libs << dep.path
		}
	}
	if lib.kind == .static {
		return BuiltLib{
			name:     lib.name
			kind:     .static
			path:     archive_objects(req, lib.name, objects, cache_dir, a)!
			exports:  exports
			libs:     libs
			ld_flags: ld_flags
		}
	}
	path := link_shared(req, lib, objects, deps, libs, ld_flags, has_cpp, cache_dir, a)!
	return BuiltLib{
		name:     lib.name
		kind:     .shared
		path:     path
		exports:  exports
		libs:     []string{@allocator: a}
		ld_flags: []string{@allocator: a}
	}
}

// compile_objects compiles the sources of `lib` that changed and returns the objects of all its sources.
fn compile_objects(req &NativeRequest, lib &Library, common []string, includes []string, obj_dir string, a mem.Allocator) ![]string {
	if lib.sources.len == 0 {
		return error('library ${lib.name} has no sources'@error)
	}
	jobs := []build.Job{@allocator: a}
	objects := []string{@allocator: a}
	for src in lib.sources {
		args := compile_args(req, lib, &src, common, includes, a)!
		text := os.read_file(src.path, a) or { return error('could not read "${src.path}" of library ${lib.name}: ${err.msg()}'@error) }
		key := fnv1a.sum64_string('${src.path}\x00${text}\x00${args.join('\x00', a)}'@(a)).hex()
		obj := os.join_path(obj_dir, key, '${os.file_name(src.path, a).all_before_last('.', a)}.o'@(a), a)
		objects << obj
		if cc.is_object_cached(obj, a) {
			continue
		}
		// a failed run must not leave the headers of the last compile listed for the new object
		os.rm('${obj}.deps'@(a), a) or {}
		os.mkdir_all(os.dir(obj, a), allocator: a)!
		args << '-MMD'
		args << '-MF'
		args << '${obj}.d'@(a)
		args << '-c'
		args << src.path
		args << '-o'
		args << obj
		mode := if req.arch == 'armeabi-v7a' { ' (${src.arm_mode})'@(a) } else { '' }
		jobs << build.Job{
			args:    args
			message: if req.req.verbosity > 2 { 'Compiling ${lib.name} for ${req.arch}${mode} "${os.file_name(src.path, a)}"'@(a) } else { '' }
		}
	}
	if req.req.verbosity > 1 && jobs.len > 0 {
		println('Compiling ${jobs.len} of ${objects.len} sources of ${lib.name} for ${req.arch}')
	}
	build.run_jobs(jobs, verbosity: req.req.verbosity, allocator: a)!
	for job in jobs {
		cc.save_deps(job.args[job.args.len - 1], a)!
	}
	return objects
}

// compile_args returns the compiler and its flags for `src` of `lib`, without the input and output.
fn compile_args(req &NativeRequest, lib &Library, src &Source, common []string, includes []string, a mem.Allocator) ![]string {
	is_cpp := src.lang == .cpp
	args := []string{@allocator: a}
	args << if is_cpp { req.toolchain.cxx } else { req.toolchain.cc }
	for f in req.toolchain.flags {
		args << f
	}
	for f in ndk.general_flags(a) {
		if f == '-g' && req.req.is_prod {
			continue
		}
		args << f
	}
	nf := ndk.flags(
		arch:                    req.arch
		lang:                    if is_cpp { .cpp } else { .c }
		debug:                   !req.req.is_prod
		platform_level:          req.req.min_sdk

		// `-mthumb` for all sources on `armeabi-v7a`, except those that must be `arm`
		arm_mode:                if src.arm_mode == .arm { 'arm' } else { 'thumb' }
		stl:                     lib.cpp.stl
		cpp_features:            lib.cpp.features

		// TODO workaround *new* mysterious "error: implicit declaration of function 'glVertexAttribDivisorANGLE' is invalid in C99 [-Werror,-Wimplicit-function-declaration]"
		allow_undefined_symbols: true
		allocator:               a
	)!
	for f in nf.flags {
		args << f
	}
	for f in common {
		args << f
	}
	for f in src.flags {
		args << f
	}
	for inc in includes {
		args << '-I${inc}'@(a)
	}
	return args
}

// archive_objects archives `objects` into `lib<name>.a` with `llvm-ar crsD` and returns its path.
fn archive_objects(req &NativeRequest, name string, objects []string, cache_dir string, a mem.Allocator) !string {
	key := fnv1a.sum64_string('${req.toolchain.ar}\x00${objects.join('\x00', a)}\x00${content_hashes(objects, a)}'@(a)).hex()
	path := os.join_path(cache_dir, 'lib', req.arch, key, 'lib${name}.a'@(a), a)
	if os.is_file(path, a) {
		cc.mark_used(os.dir(path, a), a)
		return path
	}
	os.mkdir_all(os.dir(path, a), allocator: a)!
	args := []string{@allocator: a}
	args << req.toolchain.ar
	args << 'crsD'
	args << path
	for obj in objects {
		args << obj
	}
	if req.req.verbosity > 1 {
		println('Archiving (static) ${name} for ${req.arch}')
	}
	build.run_or_error(args, verbosity: req.req.verbosity, allocator: a)!
	return path
}

// content_hashes returns the hashes of the content of `files`.
fn content_hashes(files []string, a mem.Allocator) string {
	hashes := []string{@allocator: a}
	for f in files {
		hashes << fnv1a.sum64(os.read_bytes(f, a) or { []u8{} }).hex()
	}
	return hashes.join(' ', a)
}

// link_shared links `objects` and the libs of the deps into `lib<name>.so` and returns its path.
fn link_shared(req &NativeRequest, lib &Library, objects []string, deps []BuiltLib, libs []string, ld_flags []string, has_cpp bool, cache_dir string, a mem.Allocator) !string {
	out_name := 'lib${lib.name}.so'@(a)
	args := []string{@allocator: a}
	args << if has_cpp { req.toolchain.cxx } else { req.toolchain.cc }
	for f in req.toolchain.flags {
		args << f
	}
	args << '-shared'
	args << '-Wl,-soname,${out_name}'@(a)
	// Android 15 devices can use 16 KB pages, Google Play requires native libs to obey this *sigh*
	args << '-Wl,-z,max-page-size=16384'
	for obj in objects {
		args << obj
	}
	for l in libs {
		args << l
	}
	for dep in deps {
		if dep.kind == .shared {
			args << dep.path
		}
	}
	nf := ndk.flags(
		arch:         req.arch
		lang:         if has_cpp { .cpp } else { .c }
		debug:        !req.req.is_prod
		stl:          lib.cpp.stl
		cpp_features: lib.cpp.features
		allocator:    a
	)!
	for f in nf.ld_flags {
		args << f
	}
	args << '-L${req.libs_dir}'@(a)
	for f in ld_flags {
		args << f
	}
	if '-ldl' !in ld_flags {
		args << '-ldl'
	}
	inputs := objects.clone(a)
	for l in libs {
		inputs << l
	}
	for dep in deps {
		inputs << dep.path
	}
	key := fnv1a.sum64_string('${args.join('\x00', a)}\x00${content_hashes(inputs, a)}'@(a)).hex()
	path := os.join_path(cache_dir, 'lib', req.arch, key, out_name, a)
	if os.is_file(path, a) {
		cc.mark_used(os.dir(path, a), a)
		return path
	}
	os.mkdir_all(os.dir(path, a), allocator: a)!
	args << '-o'
	args << path
	if req.req.verbosity > 1 {
		println('Linking (shared) ${lib.name} for ${req.arch}')
	}
	build.run_or_error(args, verbosity: req.req.verbosity, allocator: a)!
	return path
}

@[params]
pub struct FetchConfig {
	name         string // name of the dir the archive is unpacked into
	version      string
	url          string // a `.zip` archive
	sha256       string // SHA-256 of the archive, in hex
	env_override string // env variable with the path of an unpacked copy to use instead (e.g. `SDL_HOME`)
	cache_dir    string // the archive is unpacked into `<cache_dir>/<name>/<version>`
	verbosity    int
	allocator    mem.Allocator
}

// fetch returns the root dir of the unpacked archive `config.url`: the path in `config.env_override` if it is set,
// otherwise the archive is downloaded (once, verified by its SHA-256) and unpacked into `config.cache_dir`.
// The root dir is the only dir in the archive, or the unpack dir if there are several.
pub fn fetch(config FetchConfig) !string {
	a :: __pick_allocator(config.allocator, context.@allocator)
	if config.env_override != '' {
		home := os.getenv(config.env_override, a) or { '' }
		if home != '' {
			if !os.is_dir(home, a) {
				return error('`${config.env_override}` is "${home}", which is not a directory'@error)
			}
			return home.trim_right('/\\', a)
		}
	}
	unpack_dir := os.join_path(config.cache_dir, config.name, config.version, a)
	stamp := os.join_path_single(unpack_dir, '.w_fetched', a)
	if (os.read_file(stamp, a) or { '' }) == config.sha256 {
		return archive_root(unpack_dir, a)
	}
	archive := os.join_path_single(build.downloads_dir(a), os.file_name(config.url, a), a)
	if !os.is_file(archive, a) || file_sha256(archive, a) != config.sha256 {
		if config.verbosity > 0 {
			println('Downloading ${config.name} ${config.version} from "${config.url}"')
		}
		build.download(config.url, archive, config.verbosity, a)!
		got := file_sha256(archive, a)
		if got != config.sha256 {
			os.rm(archive, a) or {}
			return error('"${config.url}" has the SHA-256 ${got}, expected ${config.sha256}'@error)
		}
	}
	if config.verbosity > 1 {
		println('Unpacking "${archive}" to "${unpack_dir}"')
	}
	os.rmdir_all(unpack_dir, a) or {}
	os.mkdir_all(unpack_dir, allocator: a)!
	reader := zip.new_file_reader(archive, allocator: a)!
	reader.extract_all(unpack_dir) or {
		reader.free()
		return error('failed to unpack "${archive}" to "${unpack_dir}": ${err.msg()}'@error)
	}
	reader.free()
	os.write_file(stamp, config.sha256, a)!
	return archive_root(unpack_dir, a)
}

// file_sha256 returns the SHA-256 of the file `path` in hex, or an empty string.
fn file_sha256(path string, a mem.Allocator) string {
	data := os.read_bytes(path, a) or { return '' }
	return hex.encode(sha256.sum(data, a), a)
}

// archive_root returns the only dir in `dir`, or `dir`.
fn archive_root(dir string, a mem.Allocator) string {
	entries := os.ls(dir, a) or { return dir }
	dirs := []string{@allocator: a}
	for entry in entries {
		path := os.join_path_single(dir, entry, a)
		if os.is_dir(path, a) {
			dirs << path
		} else if entry != '.w_fetched' {
			return dir
		}
	}
	return if dirs.len == 1 { dirs[0] } else { dir }
}
