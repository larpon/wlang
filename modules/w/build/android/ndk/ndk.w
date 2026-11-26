// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import encoding.json
$import w
$import w.build
$import w.cc

pub supported_archs :: [4]string{'arm64-v8a', 'armeabi-v7a', 'x86', 'x86_64'} // Android ABI names

// NDK is the Android NDK found on the host. `root` is empty if no NDK is found.
pub struct NDK {
	root      string
	source    string // how `root` was found: env variable, SDK dir, ...
	sdk_root  string
	allocator mem.Allocator
}

// ANDROID_SDK_ROOT and ANDROID_HOME is official ENV variables to get the SDK root
// but no such conventions exists for getting the NDK.
// However ANDROID_NDK_ROOT is widely used and the `sdkmanager` has support
// for installing the NDK - and it will do so in a sub-folder (/ndk) of the SDK root.
// This is also referred to as a "Side by side" install.
// ANDROID_NDK_HOME is read too, Gradle based setups and CI actions set it.

// find returns the Android NDK of the host, `sdk_root` is the SDK it may be installed in.
pub fn find(sdk_root string, a mem.Allocator) NDK {
	alloc :: __pick_allocator(a, context.@allocator)
	for name in ['ANDROID_NDK_ROOT', 'ANDROID_NDK_HOME'] {
		root := build.env_path(name, alloc)
		if root != '' {
			if os.is_dir(root, alloc) {
				return NDK{
					sdk_root:  sdk_root
					allocator: alloc
					root:      root.trim_right('/\\', alloc)
					source:    'env ${name}'@(alloc)
				}
			}
			$if @d.debug_ndk {
				eprintln('Warning: NDK found via ${name} "${root}" is not a directory.')
			}
		}
	}
	if sdk_root != '' {
		for dir in ['ndk', 'ndk-bundle'] {
			path := os.join_path_single(sdk_root, dir, alloc)
			if os.is_dir(path, alloc) {
				return NDK{
					sdk_root:  sdk_root
					allocator: alloc
					root:      path
					source:    'SDK `${dir}` dir'@(alloc)
				}
			}
		}
	}
	// Try if ndk-which is in path
	ndk_which := os.find_abs_path_of_executable('ndk-which', alloc) or { '' }
	if ndk_which != '' {
		// ndk-which reside in some ndk roots
		root := os.real_path(os.dir(os.real_path(ndk_which, alloc), alloc), alloc)
		if os.is_dir(root, alloc) {
			return NDK{
				sdk_root:  sdk_root
				allocator: alloc
				root:      root
				source:    'found via `ndk-which` in PATH'
			}
		}
	}
	return NDK{
		sdk_root:  sdk_root
		allocator: alloc
	}
}

// min_supported_version returns the lowest NDK version W supports on the host OS.
pub fn min_supported_version() string {
	uos := os.user_os()
	if uos == 'windows' {
		return '21.4.7075529'
	}
	if uos == 'macos' {
		return '21.3.6528147'
	}
	if uos == 'linux' {
		return '21.1.6352462'
	}
	return '0.0.0'
}

// is_found returns `true` if the NDK is found.
pub fn (n &NDK) is_found() bool {
	return n.root != ''
}

// is_side_by_side returns `true` if the NDK is installed in "side-by-side" form in the SDK.
pub fn (n &NDK) is_side_by_side() bool {
	a := n.allocator
	if n.root == '' || n.sdk_root == '' {
		return false
	}
	return os.real_path(os.join_path_single(n.sdk_root, 'ndk', a), a) == os.real_path(n.root, a)
}

// versions returns the available NDK versions, highest first.
pub fn (n &NDK) versions() []string {
	a := n.allocator
	if n.root == '' {
		return []string{@allocator: a}
	}
	if !n.is_side_by_side() {
		v := ndk_version_from_source_properties(n.root, a) or { os.file_name(n.root, a) }
		return [v]
	}
	return build.ls_dirs_version_sorted(n.root, a)
}

// default_version returns the highest NDK version, or an empty string if no NDK is found.
pub fn (n &NDK) default_version() string {
	versions := n.versions()
	return if versions.len > 0 { versions[0] } else { '' }
}

// has_version returns `true` if NDK `version` is available.
pub fn (n &NDK) has_version(version string) bool {
	if !n.is_side_by_side() && version == 'ndk-bundle' {
		return os.file_name(n.root, n.allocator) == version
	}
	return version in n.versions()
}

// version_root returns the root of NDK `version`, or an empty string if it is not found.
pub fn (n &NDK) version_root(version string) string {
	a := n.allocator
	if n.root == '' {
		return ''
	}
	if !n.is_side_by_side() {
		if version == 'ndk-bundle' || version == os.file_name(n.root, a) {
			return n.root
		}
		v := ndk_version_from_source_properties(n.root, a) or { return '' }
		return if v == version { n.root } else { '' }
	}
	return os.join_path_single(n.root, version, a)
}

// ndk_version_from_source_properties returns `Pkg.Revision` of `<root>/source.properties`, or `none`.
fn ndk_version_from_source_properties(root string, a mem.Allocator) ?string {
	lines := os.read_lines(os.join_path_single(root, 'source.properties', a), a) or { return none }
	for line in lines {
		if line.contains('Pkg.Revision') {
			v := line.all_after_last('=', a).trim_space(a)
			if v == '' {
				return none
			}
			return v
		}
	}
	return none
}

// host_tag returns the prebuilt toolchain directory name of the host, like `linux-x86_64`.
// The directories of the NDK are listed instead of only trusting the build host,
// macOS NDKs use `darwin-x86_64` for both Intel and Apple silicon, Termux NDKs `linux-aarch64`.
pub fn (n &NDK) host_tag(ndk_version string) string {
	a := n.allocator
	prebuilt := os.join_path(n.version_root(ndk_version), 'toolchains', 'llvm', 'prebuilt', a)
	uos := os.user_os()
	candidates := []string{@allocator: a}
	if uos == 'linux' || uos == 'android' {
		$if @arch.arm64 {
			candidates << 'linux-aarch64'
		}
		candidates << 'linux-x86_64'
	} else if uos == 'macos' {
		candidates << 'darwin-x86_64'
		candidates << 'darwin-arm64'
	} else if uos == 'windows' {
		candidates << 'windows-x86_64'
	}
	for c in candidates {
		if os.is_dir(os.join_path_single(prebuilt, c, a), a) {
			return c
		}
	}
	entries := build.ls_dirs_version_sorted(prebuilt, a)
	return if entries.len > 0 { entries[0] } else { '' }
}

// bin_path returns the absolute path to the host architecture's `bin` directory.
// As an example: `/path/to/ndk/toolchains/llvm/prebuilt/linux-x86_64/bin`.
pub fn (n &NDK) bin_path(ndk_version string) string {
	a := n.allocator
	return os.join_path(n.version_root(ndk_version), 'toolchains', 'llvm', 'prebuilt', n.host_tag(ndk_version), 'bin', a)
}

// sysroot returns the sysroot of NDK `ndk_version`.
// NOTE "$ndk_root/sysroot/usr/include" was deprecated since NDK r19.
pub fn (n &NDK) sysroot(ndk_version string) !string {
	a := n.allocator
	path := os.join_path(n.version_root(ndk_version), 'toolchains', 'llvm', 'prebuilt', n.host_tag(ndk_version), 'sysroot', a)
	if !os.is_dir(path, a) {
		return error('couldn\'t locate sysroot at "${path}". You could try with a newer NDK version (>= r19).'@error)
	}
	return path
}

// arch_to_instruction_set maps the Android ABI `arch` to an instruction set.
// Example: assert ndk.arch_to_instruction_set('x86') == 'i686'
pub fn arch_to_instruction_set(arch string) string {
	return match arch {
		'armeabi-v7a' { 'armv7a' }
		'arm64-v8a' { 'aarch64' }
		'x86' { 'i686' }
		'x86_64' { 'x86_64' }
		else { '' }
	}
}

// compiler_triplet returns the clang target triple of the Android ABI `arch` (without API level).
pub fn compiler_triplet(arch string, a mem.Allocator) string {
	eabi := if arch == 'armeabi-v7a' { 'eabi' } else { '' }
	return '${arch_to_instruction_set(arch)}-linux-android${eabi}'@(a)
}

// lib_triplet returns the triple used for the library directories of `arch` in the sysroot.
// 32-bit ARM libraries are in `arm-linux-androideabi`, the compiler triple is `armv7a-linux-androideabi`.
pub fn lib_triplet(arch string, a mem.Allocator) string {
	if arch == 'armeabi-v7a' {
		return 'arm-linux-androideabi'
	}
	return compiler_triplet(arch, a)
}

// api_range returns the lowest and highest API level of NDK `version` from its `meta/platforms.json`.
pub fn (n &NDK) api_range(version string) !ApiRange {
	a := n.allocator
	path := os.join_path(n.version_root(version), 'meta', 'platforms.json', a)
	doc := json.parse_file(path, a)!
	min := doc.value('min').int()
	max := doc.value('max').int()
	if min <= 0 || max <= 0 {
		return error('"${path}" has no `min`/`max` API levels'@error)
	}
	return ApiRange{
		min: min
		max: max
	}
}

// ApiRange is the lowest and highest API level a NDK supports.
pub struct ApiRange {
	min int
	max int
}

// libs_path returns the directory of the system libraries of `arch` at API level `api` in the sysroot.
pub fn (n &NDK) libs_path(ndk_version string, arch string, api int) !string {
	a := n.allocator
	path := os.join_path(n.sysroot(ndk_version)!, 'usr', 'lib', lib_triplet(arch, a), api.str(), a)
	if !os.is_dir(path, a) {
		return error('couldn\'t locate libraries path "${path}". You could try with a newer NDK version.'@error)
	}
	return path
}

// apis_by_arch returns the API levels each ABI has libraries for in NDK `ndk_version`, highest first.
pub fn (n &NDK) apis_by_arch(ndk_version string) #[string][]int {
	a := n.allocator
	out := #[string][]int{@allocator: a}
	sysroot := n.sysroot(ndk_version) or { return out }
	for arch in supported_archs {
		dir := os.join_path(sysroot, 'usr', 'lib', lib_triplet(arch, a), a)
		levels := []int{@allocator: a}
		for name in build.ls_dirs_version_sorted(dir, a) {
			if name.is_int() {
				levels << name.int()
			}
		}
		for i := 1; i < levels.len; i++ {
			for j := i; j > 0 && levels[j - 1] < levels[j]; j-- {
				tmp := levels[j - 1]
				levels[j - 1] = levels[j]
				levels[j] = tmp
			}
		}
		out[arch] = levels
	}
	return out
}

// CompilerLanguage selects the C or C++ compiler.
pub enum CompilerLanguage {
	c
	cpp
}

// clang returns the `clang` (or `clang++`) of NDK `ndk_version`.
// W calls it with `--target=<triple><api>` instead of using the `<triple><api>-clang` wrapper scripts,
// on Windows those are `.cmd` files that need extra care when they are run.
pub fn (n &NDK) clang(ndk_version string, lang CompilerLanguage) !string {
	a := n.allocator
	name := if lang == .cpp { 'clang++' } else { 'clang' }
	path := os.join_path_single(n.bin_path(ndk_version), '${name}${build.dot_exe}'@(a), a)
	if !os.is_file(path, a) {
		return error('couldn\'t locate `${name}` in NDK "${ndk_version}" ("${path}"). The NDK might be corrupt.'@error)
	}
	return path
}

// target returns the `--target` value for `arch` at API level `api`.
pub fn target(arch string, api int, a mem.Allocator) string {
	return '--target=${compiler_triplet(arch, a)}${api}'@(a)
}

// check_api returns an error if NDK `ndk_version` has no libraries for `arch` at API level `api`.
// Some setups (E.g. some CI servers) the max API level reported by the default SDK will be higher than
// what the default NDK supports - report a descriptive error.
pub fn (n &NDK) check_api(ndk_version string, arch string, api int) ! {
	n.libs_path(ndk_version, arch, api) or {
		levels := n.apis_by_arch(ndk_version)[arch]
		return error('NDK "${ndk_version}" has no libraries for architecture "${arch}" at API level "${api}". You could try with a NDK version > "${ndk_version}" or use another API level (-api <level>).\nNDK "${ndk_version}" supports API levels: ${levels}'@error)
	}
}

// Tool is a tool of the NDK toolchain.
pub enum Tool {
	ar
	strip
	readelf
	nm
}

// tool returns the path of `tool` in NDK `ndk_version`.
pub fn (n &NDK) tool(tool Tool, ndk_version string, arch string) !string {
	a := n.allocator
	path := n.bin_path(ndk_version)
	name := match tool {
		.ar { 'llvm-ar' }
		.strip { 'llvm-strip' }
		.readelf { 'llvm-readelf' }
		.nm { 'llvm-nm' }
	}

	// Try `llvm-*` which was introduced as default in NDK r22 (https://github.com/android/ndk/wiki/Changelog-r22)
	llvm := os.join_path_single(path, '${name}${build.dot_exe}'@(a), a)
	if os.is_file(llvm, a) {
		return llvm
	}
	if tool == .ar {
		// NOTE: these *linux-android*-ar tools was deprecated in NDK r22 and removed in r23
		is := if arch == 'armeabi-v7a' { 'arm' } else { arch_to_instruction_set(arch) }
		eabi := if arch == 'armeabi-v7a' { 'eabi' } else { '' }
		old := os.join_path_single(path, '${is}-linux-android${eabi}-ar${build.dot_exe}'@(a), a)
		if os.is_file(old, a) {
			return old
		}
	}
	return error('couldn\'t locate "${name}" tool for architecture "${arch}". You could try with a NDK version > "${ndk_version}"'@error)
}

// clang_version returns the clang version line of `toolchains/llvm/prebuilt/<host>/AndroidVersion.txt`.
pub fn (n &NDK) clang_version(ndk_version string) string {
	a := n.allocator
	path := os.join_path(n.version_root(ndk_version), 'toolchains', 'llvm', 'prebuilt', n.host_tag(ndk_version), 'AndroidVersion.txt', a)
	lines := os.read_lines(path, a) or { return '' }
	return if lines.len > 0 { lines[0].trim_space(a) } else { '' }
}

// libcpp_shared returns the path of `libc++_shared.so` for `arch`.
// NOTE: older NDKs (<= r23) also had it in `sources/cxx-stl/llvm-libc++/libs/<abi>/`, later NDKs only in the sysroot.
pub fn (n &NDK) libcpp_shared(ndk_version string, arch string) !string {
	a := n.allocator
	path := os.join_path(n.sysroot(ndk_version)!, 'usr', 'lib', lib_triplet(arch, a), 'libc++_shared.so', a)
	if os.is_file(path, a) {
		return path
	}
	old := os.join_path(n.version_root(ndk_version), 'sources', 'cxx-stl', 'llvm-libc++', 'libs', arch, 'libc++_shared.so', a)
	if os.is_file(old, a) {
		return old
	}
	return error('couldn\'t locate `libc++_shared.so` for "${arch}" in NDK "${ndk_version}"'@error)
}

// `flags`, `general_flags`, `FlagConfig`
$load './flags.w'

// toolchain returns the C toolchain of NDK `ndk_version` for the Android ABI `arch` at API level `api`.
pub fn (n &NDK) toolchain(ndk_version string, arch string, api int, a mem.Allocator) !cc.Toolchain {
	n.check_api(ndk_version, arch, api)!
	return cc.Toolchain{
		cc:           n.clang(ndk_version, .c)!
		cxx:          n.clang(ndk_version, .cpp)!
		ar:           n.tool(.ar, ndk_version, arch)!
		kind:         .clang
		flags:        [target(arch, api, a)]
		sysroot:      n.sysroot(ndk_version)!
		version:      n.clang_version(ndk_version)
		target_os:    w.c_os_android
		// pthread is built into bionic
		builtin_libs: ['pthread']
		prod_cflags:  ['-Os']
	}
}
