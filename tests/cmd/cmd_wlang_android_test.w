// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // runs `wlang` + NDK `clang`
}

$import mem
$import os
$import w.exe
$import w.build.android
$import w.build.android.env
$import w.build.android.ndk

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

c_symbols_not_in_bionic :: [3]string{'__errno_location', 'stdout', 'getrandom'}

struct NDKTools {
	clang string
	nm    string
}

fn find_ndk_tools(a mem.Allocator) NDKTools {
	host := env.detect(a)
	assert host.ndk.is_found(), 'no Android NDK found, see `wlang android doctor`'
	version := host.ndk.default_version()
	return NDKTools{
		clang: host.ndk.clang(version, .c) or { panic(err.msg()) }
		nm:    host.ndk.tool(.nm, version, '') or { panic(err.msg()) }
	}
}

fn target(arch string, a mem.Allocator) string {
	abi := android.arch_to_abi(arch) or { panic('no Android ABI for `${arch}`') }
	return ndk.target(abi, android.default_min_sdk.int(), a)
}

fn check_android_build(w_bin string, clang string, program string, arch string, flags string) {
	a := context.temp_allocator
	tmp := os.w_tmp_dir(a)
	c_file := os.join_path(tmp, 'w_android_${os.getpid()}_${arch}.c'@(a), a)
	bin := os.join_path(tmp, 'w_android_${os.getpid()}_${arch}'@(a), a)
	res := os.execute('"${w_bin}" ${flags} -os android -arch ${arch} -o "${c_file}" "${program}"'@(a), a)
	assert res.exit_code == 0, res.output
	cc := os.execute('"${clang}" ${target(arch, a)} -fPIE -pie -o "${bin}" "${c_file}" -llog -lm'@(a), a)
	os.rm(c_file, a) or {}
	os.rm(bin, a) or {}
	assert cc.exit_code == 0, '${arch} ${flags}: ${cc.output}'
	for sym in c_symbols_not_in_bionic {
		assert !cc.output.contains('\'${sym}\''), '${arch} ${flags}: ${cc.output}'
	}
}

fn test_android_cross_builds() {
	a := context.temp_allocator
	clang := find_ndk_tools(a).clang
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	program := os.join_path(os.w_tmp_dir(a), 'w_android_${os.getpid()}.w'@(a), a)
	os.write_file(program, c_program, a) or { panic(err.msg()) }
	for arch in android.supported_archs {
		check_android_build(w_bin, clang, program, arch, '')
	}
	check_android_build(w_bin, clang, program, 'arm64', '-backtrace -d android_no_log_redirect')
	os.rm(program, a) or {}
}

fn test_android_app_library() {
	a := context.temp_allocator
	tools := find_ndk_tools(a)
	w_bin := exe.w(allocator: a) or { panic(err.msg()) }
	program := os.join_path(os.dir(@w.modules, a), 'examples', 'android', 'hello', 'main.w', a)
	tmp := os.w_tmp_dir(a)
	c_file := os.join_path(tmp, 'w_android_app_${os.getpid()}.c'@(a), a)
	lib := os.join_path(tmp, 'libw_android_app_${os.getpid()}.so'@(a), a)
	res := os.execute('"${w_bin}" -shared -os android -arch arm64 -o "${c_file}" "${program}"'@(a), a)
	assert res.exit_code == 0, res.output
	cc := os.execute('"${tools.clang}" ${target('arm64', a)} -shared -fPIC -o "${lib}" "${c_file}" -llog -landroid -lEGL -lGLESv3 -lm'@(a), a)
	os.rm(c_file, a) or {}
	assert cc.exit_code == 0, cc.output
	syms := os.execute('"${tools.nm}" -D --defined-only "${lib}"'@(a), a)
	os.rm(lib, a) or {}
	assert syms.exit_code == 0, syms.output
	assert syms.output.contains(' T ANativeActivity_onCreate'), syms.output
	assert syms.output.contains(' T __w_main'), syms.output
	println('ok')
}
