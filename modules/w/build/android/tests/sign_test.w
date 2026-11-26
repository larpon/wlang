$test {
	backends: c
	os: nix
}

// The keystores are the keytool 17 test keystores of `modules/crypto/keystore/tests`.
// Tests use `apksigner`, `aapt2` and `jarsigner` *of the Android SDK and a JDK*.

$import mem
$import os
$import archive.zip
$import w.build
$import w.build.android
$import w.build.android.env

c_debug_fingerprint :: '8e93f3176c17b5979a39f309d4b2004cdce32ea84c0c95d808413ca401a35a94' // debug.p12 certificate
c_jks_fingerprint :: '6680048d561288dad7213b1568eeff8c702c102ff4893c128619cac6f1bbf05b' // debug.jks certificate
c_long_name :: 'res/a_very_long_directory_name_for_line_wrapping/another_long_directory_name/a_file_name_that_needs_two_continuation_lines_of_the_manifest.txt' // manifest name of more than two lines

fn load_test_signer(name string, a mem.Allocator) android.Signer {
	path := os.join_path(@code.dir, '..', '..', '..', '..', 'crypto', 'keystore', 'tests', name, a)
	ks := android.Keystore{
		path: path
	}
	return android.load_signer(&ks, a) or { panic(err.msg()) }
}

fn temp_dir(name string, a mem.Allocator) string {
	dir := os.join_path_single(os.w_tmp_dir(a), 'w_app_sign_${name}_${os.getpid()}'@(a), a)
	os.rmdir_all(dir, a) or {}
	os.mkdir_all(dir, allocator: a) or { panic(err.msg()) }
	return dir
}

fn pseudo_random_bytes(n int, a mem.Allocator) []u8 {
	out := []u8{cap: n, @allocator: a}
	state := u32(12345)
	for _ in 0..n {
		state = state * u32(1103515245) + u32(12345)
		out << u8(state >> u32(24))
	}
	return out
}

fn write_unsigned_apk(path string, linked_apk string, a mem.Allocator) {
	w := zip.new_file_writer(path, allocator: a, align: 4, align_so: 16384, zip64: .never) or { panic(err.msg()) }
	if linked_apk != '' {
		r := zip.new_file_reader(linked_apk, allocator: a) or { panic(err.msg()) }
		for i in 0..r.len() {
			w.copy_entry(r, i) or { panic(err.msg()) }
		}
		r.free()
	}
	w.add_string('classes.dex', 'dex\n035\x00 not really a dex file') or { panic(err.msg()) }
	w.add_bytes('lib/arm64-v8a/libmain.so', pseudo_random_bytes(5000, a), method: .stored) or { panic(err.msg()) }
	w.add_string(c_long_name, 'hello hello hello hello') or { panic(err.msg()) }
	w.add_bytes('assets/big.bin', pseudo_random_bytes(2500000, a), method: .stored) or { panic(err.msg()) }
	w.close() or { panic(err.msg()) }
	w.free()
}

fn read_file_bytes(path string, a mem.Allocator) []u8 {
	return os.read_bytes(path, a) or { panic(err.msg()) }
}

fn verify_error(data []u8, a mem.Allocator) string {
	android.verify_data(data, a) or { return err.msg().clone(a) }
	return ''
}

fn test_signature_file_name() {
	a := context.temp_allocator
	assert android.signature_file_name('androiddebugkey', a) == 'ANDROIDD'
	assert android.signature_file_name('my.key', a) == 'MY_KEY'
	assert android.signature_file_name('Up-load_1', a) == 'UP-LOAD_'
}

fn test_sign_and_verify_in_w() {
	arena := mem.make_arena(cap: 16 * 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	dir := temp_dir('w', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	unsigned := os.join_path_single(dir, 'unsigned.apk', a)
	write_unsigned_apk(unsigned, '', a)
	signer := load_test_signer('debug.p12', a)
	data := read_file_bytes(unsigned, a)

	signed := android.sign_apk_data(data, &signer, 21, a) or { panic(err.msg()) }
	res := android.verify_data(signed, a) or { panic(err.msg()) }
	assert res.is_v1 && res.is_v2 && res.is_v3
	text := res.text(a)
	assert text.contains('Signer #1 certificate SHA-256 digest: ${c_debug_fingerprint}'@(a))
	r := zip.new_bytes_reader(signed, allocator: a) or { panic(err.msg()) }
	manifest_bytes := r.extract_to_bytes(r.index_of('META-INF/MANIFEST.MF')) or { panic(err.msg()) }
	manifest := manifest_bytes.bytestr(a)
	r.free()

	assert manifest.starts_with('Manifest-Version: 1.0\r\n\r\n')
	assert manifest.contains('Name: ${c_long_name.substr(0, 64, a)}\r\n ${c_long_name.substr(64, 133, a)}\r\n ${c_long_name.substr(133, int(c_long_name.len), a)}\r\nSHA-256-Digest: '@(a))

	signed24 := android.sign_apk_data(data, &signer, 24, a) or { panic(err.msg()) }
	res24 := android.verify_data(signed24, a) or { panic(err.msg()) }
	assert !res24.is_v1 && res24.is_v2 && res24.is_v3

	jks_signer := load_test_signer('debug.jks', a)
	resigned := android.sign_apk_data(signed, &jks_signer, 21, a) or { panic(err.msg()) }
	res2 := android.verify_data(resigned, a) or { panic(err.msg()) }
	assert res2.is_v1 && res2.is_v2 && res2.is_v3
	assert res2.text(a).contains(c_jks_fingerprint)
}

fn test_tampered_apk_does_not_verify() {
	arena := mem.make_arena(cap: 16 * 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	dir := temp_dir('tamper', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	unsigned := os.join_path_single(dir, 'unsigned.apk', a)
	write_unsigned_apk(unsigned, '', a)
	signer := load_test_signer('debug.p12', a)
	signed := android.sign_apk_data(read_file_bytes(unsigned, a), &signer, 21, a) or { panic(err.msg()) }
	r := zip.new_bytes_reader(signed, allocator: a) or { panic(err.msg()) }
	big_offset := int(r.entry_data_offset(r.index_of('assets/big.bin')) or { panic(err.msg()) })
	r.free()

	changed := signed.clone(a)
	changed[big_offset + 2000000] = changed[big_offset + 2000000] ^ u8(1)
	assert verify_error(changed, a).contains('content digest does not match')
	// the last byte of the central directory is part of the last entry name
	in_block := signed.clone(a)
	in_block[in_block.len - 23] = in_block[in_block.len - 23] ^ u8(1)
	assert verify_error(in_block, a) != ''
	unsigned_data := read_file_bytes(unsigned, a)
	assert verify_error(unsigned_data, a).contains('not signed')
}

fn test_jar_sign_aab() {
	arena := mem.make_arena(cap: 16 * 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	dir := temp_dir('aab', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	unsigned := os.join_path_single(dir, 'unsigned.aab', a)
	w := zip.new_file_writer(unsigned, allocator: a, zip64: .never) or { panic(err.msg()) }
	w.add_string('BundleConfig.pb', 'config') or { panic(err.msg()) }
	w.add_string('base/manifest/AndroidManifest.xml', 'manifest manifest manifest') or { panic(err.msg()) }
	w.add_bytes('base/dex/classes.dex', pseudo_random_bytes(3000, a)) or { panic(err.msg()) }
	w.close() or { panic(err.msg()) }
	w.free()
	signed := os.join_path_single(dir, 'signed.aab', a)
	signer := load_test_signer('debug.jks', a)
	android.sign_jar_file(unsigned, signed, &signer, a) or { panic(err.msg()) }
	res := android.verify_file(signed, a) or { panic(err.msg()) }
	assert res.is_v1 && !res.is_v2 && !res.is_v3
	assert res.text(a).contains(c_jks_fingerprint)

	e := env.detect(a)
	assert e.jdk.is_found(), 'no JDK found, install one or set JAVA_HOME'
	jarsigner := e.jdk.tool('jarsigner') or { panic(err.msg()) }
	out := build.run([jarsigner, '-verify', signed], env: e.jdk.java_env(), allocator: a)
	assert out.exit_code == 0, out.output
	assert out.output.contains('jar verified.'), out.output
}

struct Tools {
	apksigner   string
	aapt2       string
	android_jar string
	env         #[string]string
}

fn find_tools(a mem.Allocator) ?Tools {
	e := env.detect(a)
	if !e.sdk.is_found() || !e.jdk.is_found() {
		return none
	}
	apksigner := e.sdk.build_tool(e.sdk.default_build_tools_version(), 'apksigner', true)
	android_jar := e.sdk.android_jar(e.sdk.default_api_level())
	if !os.is_file(apksigner, a) || e.aapt2() == '' || !os.is_file(android_jar, a) {
		return none
	}
	return Tools{
		apksigner:   apksigner
		aapt2:       e.aapt2()
		android_jar: android_jar
		env:         e.jdk.java_env()
	}
}

fn write_linked_apk(t &Tools, dir string, path string, a mem.Allocator) {
	manifest := os.join_path_single(dir, 'AndroidManifest.xml', a)
	os.write_file(manifest, '<manifest xmlns:android="http://schemas.android.com/apk/res/android" package="io.w.signtest"><uses-sdk android:minSdkVersion="21" android:targetSdkVersion="33"/><application/></manifest>', a) or { panic(err.msg()) }
	build.run_or_error([t.aapt2, 'link', '-o', path, '-I', t.android_jar, '--manifest', manifest], allocator: a) or {
		panic(err.msg())
	}
}

fn test_apksigner_and_w_verify_each_other() {
	arena := mem.make_arena(cap: 16 * 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	t := find_tools(a) or {
		panic('no Android SDK with apksigner, aapt2 and a platform, or no JDK found')
	}
	dir := temp_dir('apksigner', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	linked := os.join_path_single(dir, 'linked.apk', a)
	write_linked_apk(&t, dir, linked, a)
	unsigned := os.join_path_single(dir, 'unsigned.apk', a)
	write_unsigned_apk(unsigned, linked, a)
	signer := load_test_signer('debug.p12', a)
	for min_sdk in [21, 24] {
		signed := os.join_path_single(dir, 'w${min_sdk}.apk'@(a), a)
		android.sign_apk_file(unsigned, signed, &signer, min_sdk, a) or { panic(err.msg()) }
		out := build.run([t.apksigner, 'verify', '-v', '--print-certs', '--min-sdk-version', min_sdk.str(), signed],
			env:       t.env
			allocator: a
		)
		assert out.exit_code == 0, out.output
		assert out.output.contains('Verified using v1 scheme (JAR signing): ${min_sdk < 24}'@(a)), out.output
		assert out.output.contains('Verified using v2 scheme (APK Signature Scheme v2): true'), out.output
		assert out.output.contains('Verified using v3 scheme (APK Signature Scheme v3): true'), out.output
		assert out.output.contains('Signer #1 certificate SHA-256 digest: ${c_debug_fingerprint}'@(a)), out.output
	}

	keystore := os.join_path(@code.dir, '..', '..', '..', '..', 'crypto', 'keystore', 'tests', 'debug.jks', a)
	by_tool := os.join_path_single(dir, 'apksigner.apk', a)
	build.run_or_error([
		t.apksigner,
		'sign',
		'--ks',
		keystore,
		'--ks-pass',
		'pass:android',
		'--min-sdk-version',
		'21',
		'--out',
		by_tool,
		unsigned,
	], env: t.env, allocator: a) or { panic(err.msg()) }
	res := android.verify_file(by_tool, a) or { panic(err.msg()) }
	assert res.is_v1 && res.is_v2 && res.is_v3
	assert res.text(a).contains('Signer #1 certificate SHA-256 digest: ${c_jks_fingerprint}'@(a))
}

fn test_generate_debug_keystore() {
	arena := mem.make_arena(cap: 16 * 1024 * 1024, grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	dir := temp_dir('keystore', a)
	defer {
		os.rmdir_all(dir, a) or {}
	}
	ks := android.generate_debug_keystore(os.join_path_single(dir, 'debug.keystore', a), a) or { panic(err.msg()) }
	assert ks.is_debug()
	signer := android.load_signer(&ks, a) or { panic(err.msg()) }
	assert signer.name == 'ANDROIDD'
	assert signer.cert.subject.str(a) == 'CN=, OU=, O=, L=, ST=, C=US'
	assert signer.key.public_key.size() == 256
}
