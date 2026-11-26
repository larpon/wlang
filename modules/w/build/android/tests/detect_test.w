$test {
	backends: c
	os: nix
}
$import mem
$import os
$import w.build.android
$import w.build.android.env
$import w.build.android.ndk

// fake_sdk makes a minimal SDK and NDK tree in `root`.
fn fake_sdk(root string, a mem.Allocator) {
	for dir in [
		'platforms/android-21',
		'platforms/android-33',
		'platforms/android-S',
		'build-tools/29.0.3',
		'build-tools/33.0.2',
		'build-tools/debian',
		'ndk/25.1.8937393/meta',
		'ndk/27.1.12297006/meta',
		'ndk/27.1.12297006/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/21',
		'ndk/27.1.12297006/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/35',
		'ndk/27.1.12297006/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/arm-linux-androideabi/21',
	] {
		os.mkdir_all(os.join_path_single(root, dir, a), allocator: a) or { panic(err.msg()) }
	}
	os.write_file(os.join_path_single(root, 'ndk/27.1.12297006/meta/platforms.json', a), '{"min": 21, "max": 35}', a) or { panic(err.msg()) }
}

fn test_detect_with_env() {
	arena := mem.make_arena(cap: 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	root := os.join_path_single(os.w_tmp_dir(a), 'w_app_fake_sdk_${os.getpid()}'@(a), a)
	defer {
		os.rmdir_all(root, a) or {}
	}
	fake_sdk(root, a)
	os.setenv('ANDROID_SDK_ROOT', root, true)
	os.unsetenv('ANDROID_HOME')
	os.unsetenv('ANDROID_NDK_ROOT')
	os.unsetenv('ANDROID_NDK_HOME')
	e := env.detect(a)
	assert e.sdk.root == root
	assert e.sdk.source == 'env ANDROID_SDK_ROOT'
	assert e.ndk.root == os.join_path_single(root, 'ndk', a)
	assert e.ndk.is_side_by_side()
	assert e.sdk.apis_available() == [33, 21]
	assert e.sdk.default_api_level() == 33
	assert e.sdk.build_tools_available() == ['33.0.2', '29.0.3', 'debian']
	assert e.ndk.versions() == ['27.1.12297006', '25.1.8937393']
	assert e.ndk.default_version() == '27.1.12297006'
	r := e.ndk.api_range('27.1.12297006')!
	assert r.min == 21 && r.max == 35
	assert e.ndk.host_tag('27.1.12297006') == 'linux-x86_64'
	apis := e.ndk.apis_by_arch('27.1.12297006')
	assert apis['arm64-v8a'] == [35, 21]
	assert apis['armeabi-v7a'] == [21]
	e.ndk.check_api('27.1.12297006', 'arm64-v8a', 21)!
	e.ndk.check_api('27.1.12297006', 'x86', 21) or {
		assert err.msg().contains('no libraries for architecture "x86"')
		return
	}
	assert false
}

fn test_arch_names() {
	assert android.arch_to_abi('arm64')? == 'arm64-v8a'
	assert android.arch_to_abi('armeabi-v7a')? == 'armeabi-v7a'
	assert android.abi_to_arch('x86') == 'i386'
	assert android.arch_to_abi('x86_64')? == 'x86_64'
	assert (android.arch_to_abi('riscv64') or { '' }) == ''
	for i, arch in android.supported_archs {
		assert android.arch_to_abi(arch)? == ndk.supported_archs[i]
		assert android.abi_to_arch(ndk.supported_archs[i]) == arch
	}
	assert ndk.compiler_triplet('armeabi-v7a') == 'armv7a-linux-androideabi'
	assert ndk.lib_triplet('armeabi-v7a') == 'arm-linux-androideabi'
	assert ndk.target('x86_64', 21) == '--target=x86_64-linux-android21'
}

fn test_ndk_flags() {
	f := ndk.flags(arch: 'armeabi-v7a', debug: false, platform_level: 21)!
	assert '-Oz' in f.flags && '-mthumb' in f.flags && '-mfpu=vfpv3-d16' in f.flags && '-mstackrealign' in f.flags
	assert '-Wl,--no-rosegment' in f.ld_flags && '-Wl,--no-undefined' in f.ld_flags
	cpp := ndk.flags(arch: 'arm64-v8a', lang: .cpp, platform_level: 29, stl: 'c++_shared')!
	assert '-frtti' in cpp.flags && '-O0' in cpp.flags
	assert '-Wl,--no-rosegment' !in cpp.ld_flags
	ndk.flags(arch: 'x86', lang: .cpp, stl: 'bad') or {
		assert err.msg() == 'Invalid Android STL: bad'
		return
	}
	assert false
}
