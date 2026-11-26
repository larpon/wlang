// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import archive.zip
$import hash.fnv1a
$import semver
$import term.message
$import w.build
$import w.build.android.dex as dexer
$import w.build.android.env

c_ks_pass_env :: 'W_APP_KS_PASS' // env variable of the keystore password for a signing tool child process
c_key_pass_env :: 'W_APP_KEY_PASS' // env variable of the key password for a signing tool child process

// PackageOptions are the inputs of `package`.
pub struct PackageOptions {
	base_files string // package base files (`platforms/android`)
	libs_dir   string // `<libs_dir>/<abi>/*.so` from `compile`
	extras     PackageExtras
	java_min_8 bool // a plugin needs Java source level 8 (lambdas)
	keystore   Keystore
}

// package outputs one of the supported Android package formats based on `opt`.
pub fn package(host &env.Env, opt &Options, po PackageOptions) ! {
	a := opt.allocator
	opt.verbose(1, 'Preparing package "${opt.common.app_id}"...'@(a))
	// Validate package_id to our best effort
	check_package_id(opt.common.app_id) or {
		return error('"${opt.common.app_id}" is not a valid package id:\n${err.msg()}.\nPlease consult the Android documentation for details:\nhttps://developer.android.com/studio/build/application-id'@error)
	}
	if opt.common.is_prod {
		check_no_developer_team_package_id(opt.common.app_id, opt.default_package_id)!
		if po.keystore.is_debug() {
			message.eprintln(.warning, 'It looks like you are using the debug.keystore file to sign your application built in production mode ("-prod").')
		}
	}
	base := prepare_package_base(opt, po.base_files, &po.extras)!
	if opt.package_format == 'aab' {
		package_aab(host, opt, po, base)!
	} else {
		package_apk(host, opt, po, base)!
	}
}

// java_source_level returns the `-source`/`-target` level for `javac`: `1.7` like vab, `1.8` from JDK 20 (which
// dropped 7) or if a plugin needs lambdas.
fn java_source_level(host &env.Env, java_min_8 bool) string {
	jdk := build.semver_of(host.jdk.version(), host.allocator)
	if java_min_8 || jdk >= semver.version(20, 0, 0) {
		return '1.8'
	}
	return '1.7'
}

// compile_java compiles the Java sources of `java_dirs` and `gen_dir` (`R.java`) to `.class` files in
// `classes_dir`. The compile is skipped if nothing it depends on changed.
fn compile_java(host &env.Env, opt &Options, java_dirs []string, gen_dir string, classes_dir string, android_jar string, java_min_8 bool) ! {
	a := opt.allocator
	sources := []string{@allocator: a}
	for dir in java_dirs {
		for f in os.walk_ext(dir, '.java', allocator: a) {
			sources << f
		}
	}
	for f in os.walk_ext(gen_dir, '.java', allocator: a) {
		sources << f
	}
	sources.sort()
	os.rmdir_all(classes_dir, a) or {}
	os.mkdir_all(classes_dir, allocator: a)!
	if sources.len == 0 {
		return
	}
	javac := host.jdk.tool('javac')!
	level := java_source_level(host, java_min_8)
	opt.verbose(2, 'Compiling java sources ${level}/${level}...'@(a))
	args := []string{@allocator: a}
	args << javac
	args << '-source'
	args << level
	args << '-target'
	args << level
	if build.semver_of(host.jdk.version(), a) >= semver.version(21, 0, 0) {
		// "source value 8 is obsolete" warnings
		args << '-Xlint:-options'
	}
	args << '-bootclasspath'
	args << android_jar
	args << '-classpath'
	// `javac` needs `LambdaMetafactory` for lambdas, `android.jar` has no such class, build-tools have stubs
	lambda_stubs := os.join_path(host.sdk.build_tools_root(), opt.build_tools, 'core-lambda-stubs.jar', a)
	sep := $if @os.windows { ';' } $else { ':' }
	args << if os.is_file(lambda_stubs, a) { '${classes_dir}${sep}${lambda_stubs}'@(a) } else { classes_dir }
	args << '-encoding'
	args << 'UTF-8'
	args << '-d'
	args << classes_dir
	for s in sources {
		args << s
	}
	build.run_or_error(args, verbosity: opt.common.verbosity, allocator: a)!
}

// dex converts the `.class` files of `classes_dir` to `classes*.dex` files in `out_dir`.
// The result is cached by the content of the class files and the options.
fn dex(host &env.Env, opt &Options, classes_dir string, out_dir string, android_jar string) ! {
	a := opt.allocator
	class_files := os.walk_ext(classes_dir, '.class', allocator: a)
	class_files.sort()
	os.mkdir_all(out_dir, allocator: a)!
	if class_files.len == 0 {
		return
	}
	key_parts := []string{@allocator: a}
	for f in class_files {
		key_parts << f.all_after(classes_dir, a)
		key_parts << os.read_file(f, a) or { '' }
	}
	key_parts << '${opt.min_sdk} ${opt.common.is_prod} ${android_jar} ${opt.build_tools} ${opt.dexer}'@(a)
	key := fnv1a.sum64_string(key_parts.join('\x00', a)).hex()
	cache := os.join_path(build.cache_dir(a), 'android', 'dex', key, a)
	if opt.common.cache && os.is_file(os.join_path_single(cache, 'classes.dex', a), a) {
		opt.verbose(2, 'Using cached dex files')
		os.cp_all(cache, out_dir, true, a)!
		return
	}
	if opt.dexer == 'tool' {
		dex_with_tool(host, opt, class_files, out_dir, android_jar)!
	} else {
		// W converts the classes itself, `d8`/`dx` are used with `-dexer tool`
		files := dexer.convert(class_files, min_api: opt.min_sdk, release: opt.common.is_prod, lib_jars: [android_jar], allocator: a) or {
			return error('converting Java classes to dex failed: ${err.msg()}\n(`-dexer tool` uses the `d8` of the build-tools instead)'@error)
		}
		dexer.write_files(files, out_dir, a)!
	}
	os.rmdir_all(cache, a) or {}
	os.mkdir_all(cache, allocator: a)!
	os.cp_all(out_dir, cache, true, a)!
}

// dex_with_tool dexes with `d8` (build-tools >= 28.0.1) or `dx`.
fn dex_with_tool(host &env.Env, opt &Options, class_files []string, out_dir string, android_jar string) ! {
	a := opt.allocator
	// `d8` is not available prior to build-tools v28.0.1
	if build.semver_of(opt.build_tools, a) >= semver.version(28, 0, 1) {
		d8 := patched_tool(host, host.sdk.build_tool(opt.build_tools, 'd8', true), a)
		classes_zip := os.join_path_single(out_dir, 'classes.zip', a)
		args := []string{@allocator: a}
		args << d8
		args << '--min-api'
		args << opt.min_sdk.str()
		args << if opt.common.is_prod { '--release' } else { '--debug' }
		args << '--lib'
		args << android_jar
		args << '--output'
		args << classes_zip
		for f in class_files {
			// passed as arguments without a shell, vab had to quote names with `$`
			args << f
		}
		build.run_or_error(args, env: host.jdk.java_env(), verbosity: opt.common.verbosity, allocator: a)!
		unzip(classes_zip, out_dir, a)!
		os.rm(classes_zip, a)!
		return
	}
	dx := patched_tool(host, host.sdk.build_tool(opt.build_tools, 'dx', true), a)
	classes_dir := os.dir(class_files[0], a)
	build.run_or_error([dx, '--dex', '--output=${os.join_path_single(out_dir, 'classes.dex', a)}'@(a), classes_dir],
		env:       host.jdk.java_env()
		verbosity: opt.common.verbosity
		allocator: a
	)!
}

// patched_tool returns a copy of the Windows build-tools script `tool` that works with Java > 8.
// TODO Workaround dx and Java > 8 (1.8.0) BUG
// Error message we are trying to prevent:
// -Djava.ext.dirs=C:<path>lib is not supported.  Use -classpath instead.
// vab wrote `<name>_patched.bat` next to the tool, which fails on read only SDKs, the copy is in the cache.
fn patched_tool(host &env.Env, tool string, a mem.Allocator) string {
	$if !@os.windows {
		return tool
	}
	if build.semver_of(host.jdk.version(), a) <= semver.version(1, 8, 0) || !os.exists(tool, a) {
		return tool
	}
	contents := os.read_file(tool, a) or { return tool }
	if !contents.contains('-Djava.ext.dirs=') {
		return tool
	}
	dir := os.join_path(build.cache_dir(a), 'android', 'patched', os.file_name(os.dir(tool, a), a), a)
	patched := os.join_path_single(dir, os.file_name(tool, a), a)
	if !os.exists(patched, a) {
		os.mkdir_all(dir, allocator: a) or { return tool }
		// the script finds its jars relative to itself
		fixed := contents.replace_once('-Djava.ext.dirs=', '-classpath ', a).replace('%~dp0', '${os.dir(tool, a)}\\', a)
		os.write_file(patched, fixed, a) or { return tool }
	}
	return patched
}

// link_resources compiles the resources and links them with the manifest and the assets into `out_apk`.
// `proto` writes the protobuf format bundletool needs.
fn link_resources(host &env.Env, opt &Options, base PackageBase, gen_dir string, out_apk string, proto bool) ! {
	a := opt.allocator
	aapt2 := host.aapt2()
	if aapt2 == '' {
		return error('The tool `aapt2` is needed for package building, run `wlang android install aapt2`')
	}
	android_jar := host.sdk.android_jar(opt.api_level)
	compiled := os.join_path_single(base.package_path, 'compiled_resources.zip', a)
	opt.verbose(2, 'Compiling resources...')
	// NOTE `aapt2 compile res/**/*` is a shell glob that does not work on all platforms (vab compiled each file
	// on Windows), `--dir` works on all hosts with one call.
	build.run_or_error([aapt2, 'compile', '--dir', base.res_path, '-o', compiled],
		verbosity: opt.common.verbosity
		allocator: a
	)!
	opt.verbose(2, 'Preparing resources and assets...')
	os.mkdir_all(gen_dir, allocator: a)!
	args := []string{@allocator: a}
	args << aapt2
	args << 'link'
	if proto {
		args << '--proto-format'
	}
	args << '-o'
	args << out_apk
	args << '-I'
	args << android_jar
	args << '--manifest'
	args << base.manifest
	args << '-A'
	args << base.assets_path
	args << '--auto-add-overlay'
	args << '--java'
	args << gen_dir
	args << compiled
	build.run_or_error(args, verbosity: opt.common.verbosity, allocator: a)!
}

// package_apk outputs an Android .apk package file.
fn package_apk(host &env.Env, opt &Options, po PackageOptions, base PackageBase) ! {
	a := opt.allocator
	android_jar := host.sdk.android_jar(opt.api_level)
	gen_dir := os.join_path_single(base.package_path, 'gen', a)
	linked := os.join_path_single(base.package_path, 'linked.apk', a)
	link_resources(host, opt, base, gen_dir, linked, false) or {
		print_problems_in_output(err.msg(), opt, 'wlang', a)
		return err
	}
	classes_dir := os.join_path_single(base.package_path, 'classes', a)
	compile_java(host, opt, base.java_dirs, gen_dir, classes_dir, android_jar, po.java_min_8)!
	dex_dir := os.join_path_single(base.package_path, 'dex', a)
	dex(host, opt, classes_dir, dex_dir, android_jar)!

	output_fn := os.file_name(opt.common.output, a).all_before_last('.', a)
	unsigned := os.join_path_single(opt.common.work_dir, '${output_fn}.unsigned.apk'@(a), a)
	os.rm(unsigned, a) or {}
	opt.verbose(2, 'Adding dex files and libs to "${unsigned}"...'@(a))
	// The zip is written by W: stored entries 4 byte aligned and `.so` files 16 KB aligned, like
	// `zipalign -P 16 -f 4`. vab ran `aapt add` once per lib and `zipalign` on the result.
	w := zip.new_file_writer(unsigned, allocator: a, align: 4, align_so: 16384, zip64: .never)!
	r := zip.new_file_reader(linked, allocator: a)!
	for i in 0..r.len() {
		w.copy_entry(r, i)!
	}
	r.free()
	for f in os.walk_ext(dex_dir, '.dex', allocator: a) {
		w.add_file(os.file_name(f, a), f)!
	}
	add_libs(opt, w, po)!
	w.close()!
	w.free()

	sign_apk(host, opt, po.keystore, unsigned)!
}

// add_libs adds the libs of `po.libs_dir` and of `-libs` as `lib/<abi>/<name>.so`, stored (not compressed).
fn add_libs(opt &Options, w &zip.Writer, po PackageOptions) ! {
	a := opt.allocator
	added := []string{@allocator: a}
	for lib in os.walk_ext(po.libs_dir, '.so', allocator: a) {
		name := 'lib/${os.file_name(os.dir(lib, a), a)}/${os.file_name(lib, a)}'@(a)
		w.add_file(name, lib, method: .stored)!
		added << name
	}
	for lib_extra_path in opt.libs {
		for lib in os.walk_ext(lib_extra_path, '.so', allocator: a) {
			// The ABI is a directory name in the path, by convention of other Android build systems
			abi := lib_abi(lib, a)
			if abi == '' {
				message.println(.notice, 'Skipping extra lib "${lib}", no ABI directory (like `arm64-v8a`) in its path'@(a))
				continue
			}
			if abi !in opt.common.archs && !(abi == 'armeabi' && 'armeabi-v7a' in opt.common.archs) {
				opt.verbose(2, 'Skipping extra lib "${lib}", "${abi}" is not built'@(a))
				continue
			}
			name := 'lib/${abi}/${os.file_name(lib, a)}'@(a)
			if name in added {
				message.println(.notice, 'Skipping extra lib "${lib}", "${name}" is already in the package'@(a))
				continue
			}
			opt.verbose(3, 'Adding extra lib "${lib}"...'@(a))
			w.add_file(name, lib, method: .stored)!
			added << name
		}
	}
}

// lib_abi returns the Android ABI directory name in the path of `lib`, or an empty string.
fn lib_abi(lib string, a mem.Allocator) string {
	parts := lib.replace('\\', '/', a).split('/', a)
	for i := parts.len - 2; i >= 0; i-- {
		if parts[i] in supported_lib_folders {
			return parts[i]
		}
	}
	return ''
}

// sign_apk signs `unsigned` with `ks` and moves the result to `opt.common.output`.
fn sign_apk(host &env.Env, opt &Options, ks Keystore, unsigned string) ! {
	a := opt.allocator
	signed := '${unsigned.all_before_last('.unsigned.apk', a)}.apk'@(a)
	os.rm(signed, a) or {}
	if opt.signer == 'tool' {
		sign_apk_with_tool(host, opt, ks, unsigned, signed)!
	} else {
		opt.verbose(2, 'Signing "${unsigned}" with APK ${if opt.min_sdk < 24 { 'v1, ' } else { '' }}v2 and v3 signatures...'@(a))
		signer := load_signer(&ks, a)!
		sign_apk_file(unsigned, signed, &signer, opt.min_sdk, a)!
		verify_file(signed, a)!
	}
	move_to_output(opt, signed)!
}

// sign_apk_with_tool signs `unsigned` with `ks` to `signed` with `apksigner`.
fn sign_apk_with_tool(host &env.Env, opt &Options, ks Keystore, unsigned string, signed string) ! {
	a := opt.allocator
	apksigner := patched_tool(host, host.sdk.build_tool(opt.build_tools, 'apksigner', true), a)
	// The passwords go to `apksigner` through its environment, vab passed `--ks-pass pass:<password>` which shows
	// up in the process list and in `-verbosity 3` output.
	tool_env := host.jdk.java_env()
	tool_env[c_ks_pass_env] = ks.password
	tool_env[c_key_pass_env] = ks.alias_password
	build.run_or_error([
		apksigner,
		'sign',
		'--ks',
		ks.path,
		'--ks-pass',
		'env:${c_ks_pass_env}'@(a),
		'--ks-key-alias',
		ks.alias,
		'--key-pass',
		'env:${c_key_pass_env}'@(a),
		'--min-sdk-version',
		opt.min_sdk.str(),
		'--out',
		signed,
		unsigned,
	], env: tool_env, verbosity: opt.common.verbosity, allocator: a)!
	build.run_or_error([apksigner, 'verify', '-v', signed], env: host.jdk.java_env(), verbosity: opt.common.verbosity, allocator: a)!
}

// move_to_output moves the finished package `product` to `opt.common.output`.
fn move_to_output(opt &Options, product string) ! {
	a := opt.allocator
	if os.is_file(opt.common.output, a) {
		opt.verbose(2, 'Removing previous output "${opt.common.output}"'@(a))
		os.rm(opt.common.output, a)!
	}
	out_dir := os.dir(opt.common.output, a)
	if out_dir != '' && out_dir != '.' {
		os.mkdir_all(out_dir, allocator: a)!
	}
	opt.verbose(2, 'Moving product from "${product}" to "${opt.common.output}"'@(a))
	os.mv_by_cp(product, opt.common.output, allocator: a) or {
		return error('error while moving product "${product}" to "${opt.common.output}": ${err.msg()}'@error)
	}
}

// package_aab outputs an Android .aab package file.
// Initially adapted from:
// https://musteresel.github.io/posts/2019/07/build-android-app-bundle-on-command-line.html
fn package_aab(host &env.Env, opt &Options, po PackageOptions, base PackageBase) ! {
	a := opt.allocator
	bundletool := host.bundletool() // Run with "java -jar ..."
	if bundletool == '' {
		return error('The tool `bundletool` is needed for AAB package building and deployment.\nPlease install bundletool manually and provide a path to it via BUNDLETOOL\nor run `wlang android install bundletool`')
	}
	android_jar := host.sdk.android_jar(opt.api_level)
	gen_dir := os.join_path_single(base.package_path, 'gen', a)
	// aapt2 link --proto-format -o temporary.apk -I android.jar --manifest ... --auto-add-overlay --java gen
	temporary := os.join_path_single(base.package_path, 'temporary.apk', a)
	link_resources(host, opt, base, gen_dir, temporary, true) or {
		print_problems_in_output(err.msg(), opt, 'wlang', a)
		return err
	}
	classes_dir := os.join_path_single(base.package_path, 'classes', a)
	compile_java(host, opt, base.java_dirs, gen_dir, classes_dir, android_jar, po.java_min_8)!
	dex_dir := os.join_path_single(base.package_path, 'dex', a)
	dex(host, opt, classes_dir, dex_dir, android_jar)!

	// The module zip: `manifest/AndroidManifest.xml`, `dex/`, `lib/`, `res/`, `assets/`, `resources.pb`.
	// NOTE vab re-zipped this with the system `zip` to work around the "Java/bundletool/ZIP64 BUG" of JDK <= 8 and
	// JDK 20 ("File 'base.zip' does not seem to be a valid ZIP file ... invalid CEN header (bad signature)"),
	// not on Windows. W writes it without ZIP64 on all hosts.
	base_zip := os.join_path_single(base.package_path, 'base.zip', a)
	os.rm(base_zip, a) or {}
	w := zip.new_file_writer(base_zip, allocator: a, zip64: .never)!
	r := zip.new_file_reader(temporary, allocator: a)!
	for i in 0..r.len() {
		entry := r.entry(i)!
		name := if entry.name == 'AndroidManifest.xml' { 'manifest/AndroidManifest.xml' } else { entry.name }
		w.copy_entry(r, i, name: name)!
	}
	r.free()
	for f in os.walk_ext(dex_dir, '.dex', allocator: a) {
		w.add_file('dex/${os.file_name(f, a)}'@(a), f)!
	}
	add_libs(opt, w, po)!
	w.close() or { return error('error while zip packing "${base_zip}": ${err.msg()}'@error) }
	w.free()

	output_fn := os.file_name(opt.common.output, a).all_before_last('.', a)
	unsigned := os.join_path_single(opt.common.work_dir, '${output_fn}.unsigned.aab'@(a), a)
	os.rm(unsigned, a) or {}
	// java -jar bundletool build-bundle --modules=base.zip --output=bundle.aab
	java := host.jdk.java_exe()
	build.run_or_error([java, '-jar', bundletool, 'build-bundle', '--modules=${base_zip}'@(a), '--output=${unsigned}'@(a)],
		verbosity: opt.common.verbosity
		allocator: a
	)!
	signed := os.join_path_single(opt.common.work_dir, '${output_fn}.aab'@(a), a)
	os.rm(signed, a) or {}
	if opt.signer == 'tool' {
		os.cp(unsigned, signed, allocator: a)!
		sign_aab_with_tool(host, opt, po.keystore, signed)!
	} else {
		opt.verbose(2, 'Signing "${unsigned}" with a JAR signature...'@(a))
		signer := load_signer(&po.keystore, a)!
		sign_jar_file(unsigned, signed, &signer, a)!
	}
	// java -jar bundletool.jar validate --bundle application.aab
	build.run_or_error([java, '-jar', bundletool, 'validate', '--bundle', signed], verbosity: opt.common.verbosity, allocator: a)!
	move_to_output(opt, signed)!
}

// sign_aab_with_tool signs the bundle `aab` in place with `jarsigner`.
fn sign_aab_with_tool(host &env.Env, opt &Options, ks Keystore, aab string) ! {
	a := opt.allocator
	jarsigner := host.jdk.tool('jarsigner')!
	tool_env := host.jdk.java_env()
	tool_env[c_ks_pass_env] = ks.password
	tool_env[c_key_pass_env] = ks.alias_password

	// jarsigner -verbose -keystore ~/.android/debug.keystore -storepass android -keypass android path/to/my.aab androiddebugkey
	build.run_or_error([
		jarsigner,
		'-keystore',
		ks.path,
		'-storepass:env',
		c_ks_pass_env,
		'-keypass:env',
		c_key_pass_env,
		'-sigalg',
		'SHA256withRSA',
		'-digestalg',
		'SHA-256',
		aab,
		ks.alias,
	], env: tool_env, verbosity: opt.common.verbosity, allocator: a)!
}
