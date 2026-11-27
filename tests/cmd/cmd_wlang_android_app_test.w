// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$test {
	backends: c // runs `wlang`, the Android SDK tools and a JDK
	os:       linux
}

$import mem
$import os
$import archive.zip
$import w.exe
$import w.build
$import w.build.android.env

fn test_android_apk() {
	a := mem.default_allocator()
	e := env.detect(a)
	assert e.sdk.is_found() && e.ndk.is_found() && e.jdk.is_found() && e.jdk.version() != '' && e.aapt2() != '', 'no Android SDK, NDK, aapt2 or JDK found, see `wlang android doctor`'
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	root := exe.root(allocator: a) or { panic(err.msg()) }
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_android_app_test_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	apk := os.join_path_single(dir, 'hello.apk', a)
	input := os.join_path(root, 'examples', 'android', 'hello', a)
	res := os.execute('${os.quoted_path(wlang, a)} -os android -arch x86_64,arm64 -o ${os.quoted_path(apk, a)} -package-id org.example.whello -app-name "W Hello" ${os.quoted_path(input, a)}'@(a), a)
	assert res.exit_code == 0, res.output
	r := zip.new_file_reader(apk, allocator: a) or { panic(err.msg()) }
	defer {
		r.free()
	}
	for name in [
		'AndroidManifest.xml', 'classes.dex',
		'resources.arsc', 'lib/x86_64/libw_hello.so',
		'lib/arm64-v8a/libw_hello.so', 'META-INF/MANIFEST.MF',
	] {
		assert r.index_of(name) >= 0, name
	}
	// `.so` files are stored + 16 KB aligned so Android can load them from the package
	i := r.index_of('lib/arm64-v8a/libw_hello.so')
	entry := r.entry(i) or { panic(err.msg()) }
	assert entry.method == 0
	assert r.entry_data_offset(i) or { panic(err.msg()) } % 16384 == 0
	bt := e.sdk.default_build_tools_version()
	zipalign := e.sdk.build_tool(bt, 'zipalign', false)
	check := os.execute('${os.quoted_path(zipalign, a)} -c -p 4 ${os.quoted_path(apk, a)}'@(a), a)
	assert check.exit_code == 0, check.output
	apksigner := e.sdk.build_tool(bt, 'apksigner', true)
	verify := build.run([apksigner, 'verify', apk], env: e.jdk.java_env(), allocator: a)
	assert verify.exit_code == 0, verify.output
}

fn test_android_apk_of_target_sub_command() {
	a := mem.default_allocator()
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	root := exe.root(allocator: a) or { panic(err.msg()) }
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_android_app_sub_command_test_${os.getpid()}'@(a), a)
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(dir, a) or {}
	}
	apk := os.join_path_single(dir, 'hello.apk', a)
	input := os.join_path(root, 'examples', 'android', 'hello', a)
	// `wlang android <input>` builds like `wlang -os android <input>`
	res := os.execute('${os.quoted_path(wlang, a)} android -arch x86_64 -o ${os.quoted_path(apk, a)} -package-id org.example.whello ${os.quoted_path(input, a)}'@(a), a)
	assert res.exit_code == 0, res.output
	assert os.is_file(apk, a)
}
