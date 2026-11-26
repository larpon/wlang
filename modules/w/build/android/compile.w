// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.build
$import w.cc
$import w.build.android.env

pub struct NativeLib {
	path      string // `.o`, `.a` (linked into `lib<name>.so`) or `.so` (next to product)
	is_shared bool
}

pub struct CompileExtras {
	cflags  #[string][]string // C flags for the program's C code
	ldflags #[string][]string // linker flags
	libs    #[string][]NativeLib
	entries []string // symbols the linker must keep (`-u`), like `ANativeActivity_onCreate`
}

// lay_out_libs copies the libraries `outputs` of the Android ABIs `archs` and the shared libraries of `native` to the
// layout of the `lib/` dir of a package, `<libs_dir>/<abi>/*.so`, and returns `libs_dir`.
fn lay_out_libs(opt &Options, native &CompileExtras, archs []string, outputs []string) !string {
	a := opt.allocator
	libs_dir := os.join_path(opt.common.work_dir, 'build', 'lib', a)
	os.rmdir_all(libs_dir, a) or {}
	os.mkdir_all(libs_dir, allocator: a)!
	for i, arch in archs {
		dst_dir := os.join_path_single(libs_dir, arch, a)
		os.mkdir_all(dst_dir, allocator: a)!
		os.cp(outputs[i], os.join_path_single(dst_dir, 'lib${opt.lib_name}.so'@(a), a), allocator: a)!
		for lib in native.libs[arch] {
			if lib.is_shared {
				os.cp(lib.path, os.join_path_single(dst_dir, os.file_name(lib.path, a), a), allocator: a)!
			}
		}
	}
	if 'armeabi-v7a' in archs && !opt.no_armeabi_copy {
		// TODO fix DT_NAME crash instead of including a copy of the armeabi-v7a lib
		// NOTE: W links with `-Wl,-soname`, which should fix it
		// TODO: verify on a device, `-no-armeabi-copy` turns this off
		armeabi_lib_dir := os.join_path_single(libs_dir, 'armeabi', a)
		os.mkdir_all(armeabi_lib_dir, allocator: a)!
		src := os.join_path(libs_dir, 'armeabi-v7a', 'lib${opt.lib_name}.so'@(a), a)
		os.cp(src, os.join_path_single(armeabi_lib_dir, 'lib${opt.lib_name}.so'@(a), a), allocator: a) or {
			return error('failed copying "${src}" to "${armeabi_lib_dir}": ${err.msg()}'@error)
		}
	}
	return libs_dir
}

// arch_build returns the NDK toolchain and the flags of the Android ABI `arch`.
fn arch_build(host &env.Env, opt &Options, arch string, extras CompileExtras) !build.ArchBuild {
	a := opt.allocator
	toolchain := host.ndk.toolchain(opt.ndk_version, arch, opt.min_sdk, a)!
	libs_path := host.ndk.libs_path(opt.ndk_version, arch, opt.min_sdk)!
	sysroot := toolchain.sysroot

	flags := cc.make_flags(a)
	flags.add_args(extras.cflags[arch], .compile, a)
	if !opt.common.is_prod {
		flags.cflags << '-O0'
		flags.cflags << '-g'
	}
	for f in [
		'-fvisibility=hidden',
		'-ffunction-sections',
		'-fdata-sections',
		'-ferror-limit=1',
		'-Wall',
		'-Wextra',
	] {
		flags.cflags << f
	}
	// An implicit declaration truncates pointers to `int` on 64-bit ABIs and crashes at run time, keep it an error
	flags.cflags << '-Werror=implicit-function-declaration'
	flags.defines << 'APPNAME="${opt.lib_name}"'@(a)
	flags.defines << 'ANDROID'
	flags.defines << '__ANDROID__'
	flags.defines << 'ANDROIDVERSION=${opt.api_level}'@(a)
	// Include NDK headers
	flags.include_dirs << os.join_path(sysroot, 'usr', 'include', a)
	flags.include_dirs << os.join_path(sysroot, 'usr', 'include', 'android', a)
	// Android ABI baselines
	match arch {
		'arm64-v8a' {
			flags.cflags << '-m64'
		}
		'armeabi-v7a' {
			flags.cflags << '-mfloat-abi=softfp'
			flags.cflags << '-m32'
			flags.cflags << '-march=armv7-a'
		}
		'x86' {
			flags.cflags << '-march=i686'
			flags.cflags << '-mssse3'
			flags.cflags << '-mfpmath=sse'
			flags.cflags << '-m32'
		}
		'x86_64' {
			flags.cflags << '-march=x86-64'
			flags.cflags << '-msse4.2'
			flags.cflags << '-mpopcnt'
			flags.cflags << '-m64'
		}
		else {}
	}
	objects := []string{@allocator: a}
	for lib in extras.libs[arch] {
		if !lib.is_shared {
			objects << lib.path
		}
	}
	// Android 15 devices can use 16 KB pages, Google Play requires native libs that also work with these
	flags.ldflags << '-Wl,-z,max-page-size=16384'
	flags.lib_dirs << libs_path
	for entry in extras.entries {
		flags.ldflags << '-u${entry}'@(a)
	}
	for lib in extras.libs[arch] {
		if lib.is_shared {
			flags.ldflags << lib.path
		}
	}
	flags.add_args(extras.ldflags[arch], .link, a)
	flags.libs << 'log'
	flags.libs << 'android'
	flags.libs << 'm'
	return build.ArchBuild{
		arch:      arch
		w_arch:    abi_to_arch(arch)
		toolchain: toolchain
		flags:     flags
		objects:   objects
	}
}
