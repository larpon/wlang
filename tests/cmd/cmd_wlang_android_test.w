// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // runs `wlang` + NDK `clang`
}

$import mem
$import os
$import w.exe

c_program :: '\$import os
\$import time
\$import async
\$import crypto.rand

fn double(n int) int {
	return n * 2
}

fn main() {
	sw := time.new_stopwatch()
	t := spawn double(21)
	buf := []u8{len: 8}
	rand.read(buf) or { panic(err.msg()) }
	print(\'partial \')
	println(\'\${t.wait()} \${os.getpid()} \${sw.elapsed().nanoseconds() >= 0} \${os.executable()}\')
	eprintln(\'to stderr \${os.stdout() != nil} \${os.stderr() != nil} \${os.stdin() != nil}\')
}
'

c_min_sdk :: 21 // default min SDK of all Android apps // TODO: should be in `android` module if it is what W's minimum supported level

c_targets :: [4][2]string{
	// `-arch`, clang target triple (excl. API level)
	[2]string{'arm64', 'aarch64-linux-android'},
	[2]string{'arm32', 'armv7a-linux-androideabi'},
	[2]string{'amd64', 'x86_64-linux-android'},
	[2]string{'i386', 'i686-linux-android'},
}

c_symbols_not_in_bionic :: [3]string{'__errno_location', 'stdout', 'getrandom'}

fn find_ndk_clang(a mem.Allocator) ?string {
	// TODO: fix this. find reliable way to get path to Android NDK - fix with TODO below!!!
	ndk := os.getenv_or('ANDROID_NDK_ROOT', '', a)
	if ndk == '' {
		sdk := os.getenv_or('ANDROID_SDK_ROOT', '', a)
		if sdk == '' {
			sdk = os.getenv_or('ANDROID_HOME', '', a)
		}
		if sdk == '' {
			sdk = os.join_path(os.home_dir(a), 'Android/Sdk', a)
		}
		ndk_dir := os.join_path(sdk, 'ndk', a)
		versions := os.ls(ndk_dir, a) or { return none }
		if versions.len == 0 {
			return none
		}
		versions.sort()
		ndk = os.join_path(ndk_dir, versions[versions.len - 1], a)
	}
	clang := os.join_path(ndk, 'toolchains/llvm/prebuilt/linux-x86_64/bin/clang', a)
	if !os.exists(clang, a) {
		return none
	}
	return clang
}

fn check_android_build(w_bin string, clang string, program string, arch string, triple string, flags string) {
	a := context.temp_allocator
	tmp := os.w_tmp_dir(a)
	c_file := os.join_path(tmp, 'w_android_${os.getpid()}_${arch}.c'@(a), a)
	bin := os.join_path(tmp, 'w_android_${os.getpid()}_${arch}'@(a), a)
	res := os.execute('"${w_bin}" ${flags} -os android -arch ${arch} -o "${c_file}" "${program}"'@(a), a)
	assert res.exit_code == 0, res.output
	cc := os.execute('"${clang}" --target=${triple}${c_min_sdk} -fPIE -pie -o "${bin}" "${c_file}" -llog -lm'@(a), a)
	os.rm(c_file, a) or {}
	os.rm(bin, a) or {}
	assert cc.exit_code == 0, '${arch} ${flags}: ${cc.output}'
	for sym in c_symbols_not_in_bionic {
		assert !cc.output.contains('\'${sym}\''), '${arch} ${flags}: ${cc.output}'
	}
}

fn test_android_cross_builds() {
	a := context.temp_allocator
	clang := find_ndk_clang(a) or { panic('no Android NDK found, see `wlang android doctor`') }
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	program := os.join_path(os.w_tmp_dir(a), 'w_android_${os.getpid()}.w'@(a), a)
	os.write_file(program, c_program, a) or { panic(err.msg()) }
	for target in c_targets {
		check_android_build(w_bin, clang, program, target[0], target[1], '')
	}
	check_android_build(w_bin, clang, program, 'arm64', 'aarch64-linux-android', '-backtrace -d android_no_log_redirect')
	os.rm(program, a) or {}
}

// TODO: enable this
// fn test_android_app_library() {
// 	a := context.temp_allocator
// 	clang := find_ndk_clang(a) or { panic('no Android NDK found, see `wlang android doctor`') }
// 	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
// 	program := os.join_path(os.dir(@w.modules, a), 'examples', 'android', 'hello', 'main.w', a)
// 	tmp := os.w_tmp_dir(a)
// 	c_file := os.join_path(tmp, 'w_android_app_${os.getpid()}.c'@(a), a)
// 	lib := os.join_path(tmp, 'libw_android_app_${os.getpid()}.so'@(a), a)
// 	res := os.execute('"${w_bin}" -shared -os android -arch arm64 -o "${c_file}" "${program}"'@(a), a)
// 	assert res.exit_code == 0, res.output
// 	cc := os.execute('"${clang}" --target=aarch64-linux-android${c_min_sdk} -shared -fPIC -o "${lib}" "${c_file}" -llog -landroid -lEGL -lGLESv3 -lm'@(a), a)
// 	os.rm(c_file, a) or {}
// 	assert cc.exit_code == 0, cc.output
// 	nm := os.join_path(os.dir(clang, a), 'llvm-nm', a)
// 	syms := os.execute('"${nm}" -D --defined-only "${lib}"'@(a), a)
// 	os.rm(lib, a) or {}
// 	assert syms.exit_code == 0, syms.output
// 	assert syms.output.contains(' T ANativeActivity_onCreate'), syms.output
// 	assert syms.output.contains(' T __w_main'), syms.output
// 	println('ok')
// }
