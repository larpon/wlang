// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.build
$import w.build.android as build_android

// libffi build plugin builds a static libffi for programs that import W's `ffi` module.
// NOTE: the `include/` headers is an auto-generated amalgamation made by `cmd/tools/libffi_merge_headers.w`.
c_libffi_version :: '3.4.6'
c_libffi_url :: 'https://github.com/libffi/libffi/archive/refs/tags/v3.4.6.zip'
c_libffi_sha256 :: 'a59f405b5327d712db7938c3d43919ab1c0fcb26bf1f41d0a5aad8684f469bd8'

// plugin returns the libffi build plugin.
pub fn plugin() build_android.Plugin {
	return build_android.Plugin{
		name:    'ffi'
		version: c_libffi_version
		native:  native
	}
}

fn native(req &build_android.NativeRequest) !build.Native {
	a := context.@allocator
	root := build_android.fetch(
		name:         'libffi'
		version:      c_libffi_version
		url:          c_libffi_url
		sha256:       c_libffi_sha256
		env_override: 'LIBFFI_HOME'
		cache_dir:    os.join_path_single(req.req.cache_dir, 'src', a)
		verbosity:    req.req.verbosity
		allocator:    a
	)!
	generated := os.join_path_single(req.req.plugin_dir, 'include', a)
	if !os.is_file(os.join_path_single(generated, 'ffi.h', a), a) {
		return error('libffi: no headers in "${generated}"'@error)
	}
	src := os.join_path_single(root, 'src', a)
	arch_dir := match req.arch {
		'arm64-v8a' { 'aarch64' }
		'armeabi-v7a' { 'arm' }
		else { 'x86' }
	}
	files := match req.arch {
		'arm64-v8a', 'armeabi-v7a' { ['ffi.c', 'sysv.S'] }
		'x86' { ['ffi.c', 'sysv.S'] }
		else { ['ffi64.c', 'ffiw64.c', 'unix64.S', 'win64.S'] }
	}
	sources := []build_android.Source{}
	for name in ['prep_cif.c', 'types.c', 'raw_api.c', 'java_raw_api.c', 'closures.c', 'tramp.c'] {
		sources << build_android.Source{
			path: os.join_path_single(src, name, a)
		}
	}
	for name in files {
		sources << build_android.Source{
			path: os.join_path(src, arch_dir, name, a)
			lang: if name.ends_with('.S') { .asm } else { .c }
		}
	}
	lib := build_android.Library{
		name:     'ffi'
		kind:     .static
		sources:  sources
		includes: [generated, os.join_path_single(root, 'include', a), src, os.join_path_single(src, arch_dir, a)]
		defines:  ['HAVE_CONFIG_H']
		flags:    ['-O2', '-fexceptions', '-fPIC']
	}
	built := build_android.build_library(req, &lib, req.req.cache_dir, a)!
	return build.Native{
		cflags:  ['-I${generated}'@(a)]
		// `-lffi` of the `ffi` module finds `libffi.a` in this dir
		ldflags: ['-L${os.dir(built.path, a)}'@(a), built.path]
	}
}
