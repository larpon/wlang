// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import archive.zip
$import semver
$import term.message
$import w.build
$import w.build.android.env
$import w.build.android.sdk
$import w.build.android.ndk

pub accepted_components :: [10]string{
	'auto', 'cmdline-tools',
	'platform-tools', 'ndk',
	'platforms', 'build-tools',
	'bundletool', 'aapt2',
	'emulator', 'system-images',
} // components `install` accepts

// Component is a component `install` can install, with its default version.
pub struct Component {
	name          string
	version       string
	bootstrap_url string // `[XXX]` is replaced with linux/mac/win (cmdline-tools) or linux/osx/windows (aapt2)
	sha1          []string // `<os>=<sha1>` of the download per `[XXX]` value, `all=<sha1>` without `[XXX]`
}

// sha1_of returns the SHA-1 of the download of `c` for the `[XXX]` value `os_name`.
pub fn (c &Component) sha1_of(os_name string) string {
	for kv in c.sha1 {
		if kv.starts_with('${os_name}='@temp) || kv.starts_with('all=') {
			return kv.all_after('=', context.temp_allocator)
		}
	}
	return ''
}

// cmdline-tools builds:
// 6858069 = cmdline-tools;3.0 <- zip structure changes *sigh*
// 6609375 = cmdline-tools;2.1 <- latest that support `sdkmanager --version` *sigh*
// 11076708 = cmdline-tools;12.0, needs Java >= 17
// cmdline-tools - Latest more or less sane version that works with the Java version used ...
// ndk - Works with `compile`
// platform - Google Play minimum (`platforms;android-<sdk.min_supported_api_level>` for older setups)
// build-tools - Version where apksigner is included from

// default_components returns the default components based on what Java version is being used.
pub fn default_components(jdk_version string, a mem.Allocator) #[string]Component {
	java_17 := build.semver_of(jdk_version, a).major >= 17
	cmdline_tools := if java_17 {
		Component{
			name:          'cmdline-tools'
			version:       '12.0'
			bootstrap_url: 'https://dl.google.com/android/repository/commandlinetools-[XXX]-11076708_latest.zip'
			sha1:          [
				'linux=d313adb7aedccf6cf0cfca51ec180f0059f5f8f8',
				'mac=37fb7dd41005b3b4ca6ea48ac27074b6fc4e3236',
				'win=3d2917302740f476999a091bc5558837c7a863c5',
			]
		}
	} else {
		Component{
			name:          'cmdline-tools'
			version:       '2.1'
			bootstrap_url: 'https://dl.google.com/android/repository/commandlinetools-[XXX]-6609375_latest.zip'
			sha1:          [
				'linux=9172381ff070ee2a416723c1989770cf4b0d1076',
				'mac=c0c6bb9f1970bfadeaac623dfabf22c3e56baaec',
				'win=e2e19c2ff584efa87ef0cfdd1987f92881323208',
			]
		}
	}
	m := #[string]Component{@allocator: a}
	m['cmdline-tools'] = cmdline_tools
	m['platform-tools'] = Component{
		name: 'platform-tools'
	}
	m['ndk'] = Component{
		name:    'ndk'
		version: if java_17 { '27.1.12297006' } else { ndk.min_supported_version() }
	}
	m['platforms'] = Component{
		name:    'platforms'
		version: if java_17 { 'android-${sdk.play_min_target_api_level}'@(a) } else { 'android-${sdk.min_supported_api_level}'@(a) }
	}
	m['build-tools'] = Component{
		name:    'build-tools'
		version: if java_17 { '35.0.0' } else { sdk.min_supported_build_tools_version }
	}
	m['bundletool'] = if java_17 {
		Component{
			name:          'bundletool'
			version:       '1.17.2'
			bootstrap_url: 'https://github.com/google/bundletool/releases/download/1.17.2/bundletool-all-1.17.2.jar'
			sha1:          ['all=0d36b5dbe373899f42ee297876da56621dfb8db3']
		}
	} else {
		Component{
			name:          'bundletool'
			version:       '1.5.0'
			bootstrap_url: 'https://github.com/google/bundletool/releases/download/1.5.0/bundletool-all-1.5.0.jar'
			sha1:          ['all=13409983ac4ae778050f768a885417bd750a03ce']
		}
	}
	m['aapt2'] = Component{
		name:          'aapt2'
		version:       '8.7.3-12006047'
		bootstrap_url: 'https://dl.google.com/android/maven2/com/android/tools/build/aapt2/8.7.3-12006047/aapt2-8.7.3-12006047-[XXX].jar'
		sha1:          [
			'linux=52a897991b1646c2ca31ada48a86cf4b3e6d3a92',
			'osx=21569692070e0c369ed147400f9ddd418e5d82c1',
			'windows=ba2ef9c808e169a4e8366bda8e7d3205a71dc42d',
		]
	}
	m['emulator'] = Component{
		name: 'emulator'
	}
	m['system-images'] = Component{
		name: 'system-images'
	}
	return m
}

// is_manageable returns `true` if the host system's SDK can be managed by `wlang`, an error with details otherwise.
pub fn is_manageable(host &env.Env) !bool {
	a := host.allocator
	if !is_writable(host.sdk.root, a) {
		return error('No permission to write in Android SDK root. Please install manually or ensure write access to "${host.sdk.root}".'@error)
	}
	// sdkmanager checks
	sdkm := host.sdkmanager()
	if sdkm == '' {
		return error('An executable `sdkmanager` seems to be missing.')
	}
	// We have detected `sdkmanager` - but does it work with the Java version? *sigh*
	// Android development will let us find out I guess:
	res := run_sdkmanager(host, ['--list'], '', 0)
	if res.exit_code != 0 {
		return error('The detected `sdkmanager` seems outdated or incompatible with the Java version used. Manual intervention is needed.\nPath: "${sdkm}"\nVersion: ${sdkmanager_version(host)}\nOutput: ${res.output}'@error)
	}
	return true
}

// run_sdkmanager runs `sdkmanager` with `args` and `--sdk_root`, answering `y` to all license questions with `input`.
// If it fails, it tries again with a workaround from stackoverflow (https://stackoverflow.com/a/51644855/1904615).
// NOTE: vab ran `set`/`export JAVA_OPTS=...` as separate commands, which never reached the next process.
fn run_sdkmanager(host &env.Env, args []string, input string, verbosity int) build.Output {
	a := host.allocator
	cmd := []string{@allocator: a}
	cmd << host.sdkmanager()
	cmd << '--sdk_root=${host.sdk.root}'@(a)
	for arg in args {
		cmd << arg
	}
	res := build.run(cmd, stdin: input, env: host.jdk.java_env(), verbosity: verbosity, timeout_ms: 1800000, allocator: a)
	if res.exit_code == 0 {
		return res
	}
	// Failed let's try a workaround from stackoverflow
	tool_env := host.jdk.java_env()
	tool_env['JAVA_OPTS'] = '-XX:+IgnoreUnrecognizedVMOptions --add-modules java.se.ee'
	return build.run(cmd, stdin: input, verbosity: verbosity, timeout_ms: 1800000, env: tool_env, allocator: a)
}

// sdkmanager_version returns the version of `sdkmanager`, `0.0.0` if it can not be found out.
pub fn sdkmanager_version(host &env.Env) string {
	a := host.allocator
	if host.sdkmanager() == '' {
		return '0.0.0'
	}
	res := build.run([host.sdkmanager(), '--version'], env: host.jdk.java_env(), timeout_ms: 60000, allocator: a)
	if res.exit_code != 0 {
		return '0.0.0'
	}
	// sdkmanager can be... Uhm.. noisy and using os.Process can hang the CI...
	// So to work around this we try to find a version string in a more
	// primitive way
	for raw_line in res.output.split_into_lines(a) {
		line := raw_line.trim_space(a)
		if !line.contains('.') {
			continue
		}
		vs := line.split('.', a)
		if vs.len < 2 || !vs[0].is_int() || !vs[1].all_before(' ', a).is_int() {
			continue
		}
		return line
	}
	return '0.0.0'
}

// is_writable returns `true` if a file can be made in the directory `dir`.
pub fn is_writable(dir string, a mem.Allocator) bool {
	if dir == '' || !os.is_dir(dir, a) {
		return false
	}
	probe := os.join_path_single(dir, '.w_write_probe_${os.getpid()}'@(a), a)
	os.write_file(probe, '', a) or { return false }
	os.rm(probe, a) or {}
	return true
}

// install_components installs various external components that `wlang` can use (`wlang android install ...`).
// `spec` is a comma separated list of `sdkmanager` compatible `name;version` tuples, like
// `"platforms;android-35,build-tools"`. A component without version uses the default version.
pub fn install_components(host &env.Env, spec string, verbosity int, exe_name string) ! {
	a := host.allocator
	defaults := default_components(host.jdk.version(), a)
	items := []string{@allocator: a}
	ensure_sdk := false
	for comp in spec.split(',', a) {
		component := comp.trim_space(a)
		if component == '' {
			continue
		}
		name := component.all_before(';', a)
		if name !in accepted_components {
			return error('component "${name}" not recognized. Available components ${accepted_components}.'@error)
		}
		if name == 'auto' {
			for n in ['cmdline-tools', 'platform-tools', 'ndk', 'build-tools', 'platforms'] {
				deploy_opt := defaults[n]
				items << if deploy_opt.version != '' { '${n};${deploy_opt.version}'@(a) } else { n }
			}
			ensure_sdk = true
			continue
		}
		version := if component.contains(';') { component.all_after(';', a) } else { defaults[name].version }
		if version == '' && name !in ['platform-tools', 'emulator', 'system-images'] {
			return error('install component "${name}" has no version.'@error)
		}
		if name == 'system-images' && component.count(';') != 3 {
			return error('install component "${name}" should be 4 fields delimited by `;`.'@error)
		}
		if name !in ['bundletool', 'aapt2'] {
			ensure_sdk = true
		}
		items << if name == 'system-images' { component } else if version != '' {
			'${name};${version}'@(a)
		} else {
			name
		}
	}
	if items.len == 0 {
		return error('nothing to install, available components ${accepted_components}'@error)
	}
	if ensure_sdk {
		ensure_sdkmanager(host, verbosity)!
	}
	for item in items {
		install_item(host, item, verbosity, exe_name)!
	}
	if verbosity > 0 {
		if spec != 'auto' {
			println('Installed ${spec} successfully')
		} else {
			println('Installed all dependencies successfully')
		}
	}
}

// install_item installs one `name;version` component.
fn install_item(host &env.Env, item string, verbosity int, exe_name string) ! {
	a := host.allocator
	name := item.all_before(';', a)
	version := if item.contains(';') { item.all_after(';', a) } else { '' }
	if verbosity > 0 {
		println('installing ${name}: "${item}"...')
	}
	match name {
		'bundletool' {
			ensure_bundletool(host, verbosity)!
			return
		}
		'aapt2' {
			ensure_aapt2(host, verbosity)!
			return
		}
		'ndk' {
			if semver.is_valid(version) {
				if build.semver_of(version, a) < build.semver_of(ndk.min_supported_version(), a) {
					message.println(.notice, 'Skipping install. NDK ${item} is lower than supported ${ndk.min_supported_version()}...'@(a))
					return
				}
			}
			if verbosity > 0 {
				println('Installing NDK (Side-by-side) "${item}"...')
			}
		}
		'build-tools' {
			if semver.is_valid(version) {
				if build.semver_of(version, a) < build.semver_of(sdk.min_supported_build_tools_version, a) {
					message.println(.notice, 'Skipping install. build-tools "${item}" is lower than supported ${sdk.min_supported_build_tools_version}...'@(a))
					return
				}
			}
		}
		'platforms' {
			level := version.all_after('-', a)
			if level.is_int() && level.int() < sdk.min_supported_api_level {
				message.println(.notice, 'Skipping install. platform ${item} is lower than supported android-${sdk.min_supported_api_level}...'@(a))
				return
			}
		}
		else {}
	}
	is_manageable(host)!
	// Accept all SDK licenses, the answers go to the standard input of `sdkmanager`
	// (vab piped `yes` on Unix and wrote a `yes.txt` for `cmd /c` on Windows)
	res := run_sdkmanager(host, [item], 'y\n'.repeat(100, a), verbosity)
	if res.exit_code != 0 {
		opt := &Options{
			allocator: a
		}
		print_problems_in_output(res.output, opt, exe_name, a)
		return error('installing "${item}" failed:\n${res.output}'@error)
	}
}

// remove_components removes SDK components with `sdkmanager --uninstall`.
pub fn remove_components(host &env.Env, spec string, verbosity int) ! {
	a := host.allocator
	is_manageable(host)!
	for comp in spec.split(',', a) {
		item := comp.trim_space(a)
		if item == '' {
			continue
		}
		res := run_sdkmanager(host, ['--uninstall', item], '', verbosity)
		if res.exit_code != 0 {
			return error('removing "${item}" failed:\n${res.output}'@error)
		}
		if verbosity > 0 {
			println('Removed ${item} successfully')
		}
	}
}

// ensure_sdkmanager bootstraps `sdkmanager` into the W cache if none is found.
fn ensure_sdkmanager(host &env.Env, verbosity int) ! {
	// Android development is a complete mess. Struggles include things like:
	// * Ever changing tool locations
	// * Missing version info from tools
	// * Core tools living their life outside the SDK (bundletool, modified AAPT2)
	// * Inconsistent versions of tools between major/minor releases.
	// * ... and who doesn't remember the big compiler change from gcc to clang ...
	// For troubleshooting and info, please see
	// https://stackoverflow.com/a/58652345
	// https://stackoverflow.com/a/61176718
	// https://stackoverflow.com/questions/60727326
	a := host.allocator
	if host.sdkmanager() != '' {
		return
	}
	// Let just cross fingers that it ends up where we want it.
	dst := os.join_path_single(sdk.cache_dir(a), 'cmdline-tools', a)
	if verbosity > 0 {
		println('No `sdkmanager` found. Bootstrapping...')
	}
	comp := default_components(host.jdk.version(), a)['cmdline-tools']
	uos := os.user_os().replace('windows', 'win', a).replace('macos', 'mac', a)
	url := comp.bootstrap_url.replace('[XXX]', uos, a)
	file := os.join_path_single(build.downloads_dir(a), os.file_name(url, a), a)
	build.download_checked(url, file, comp.sha1_of(uos), verbosity, a) or {
		return error('failed to download commandline tools needed for bootstrapping: ${err.msg()}'@error)
	}
	if verbosity > 1 {
		println('Installing `sdkmanager` to "${dst}"...')
	}
	os.mkdir_all(dst, allocator: a)!
	unzip(file, dst, a)!
	bin := os.join_path(dst, 'tools', 'bin', a)
	if os.is_dir(os.join_path(dst, 'cmdline-tools', 'bin', a), a) {
		// 6858069 = cmdline-tools;3.0 changed the zip structure, move `cmdline-tools/` to `<version>/`
		fixed_path := os.join_path_single(dst, comp.version, a)
		os.rmdir_all(fixed_path, a) or {}
		os.mv(os.join_path_single(dst, 'cmdline-tools', a), fixed_path, a)!
		bin = os.join_path_single(fixed_path, 'bin', a)
		if verbosity > 1 {
			println('Fixed `cmdline-tools` path to "${fixed_path}"...')
		}
	}
	sdkm := os.join_path_single(bin, 'sdkmanager${build.dot_bat}'@(a), a)
	$if !@os.windows {
		os.chmod(sdkm, 0o755)!
		os.chmod(os.join_path_single(bin, 'avdmanager', a), 0o755) or {}
		$if @os.linux {
			// Workaround BUG: Error: Could not find or load main class com.android.sdklib.tool.sdkmanager.SdkManagerCli
			for jarr in os.walk_ext(dst, '.jarr', allocator: a) {
				os.mv(jarr, '${jarr.all_before_last('.', a)}.jar'@(a), a)!
			}
		}
	}
	if !build.is_runnable(sdkm, a) {
		return error('failed to install commandline tools to "${bin}".'@error)
	}
	if host.sdk.root == '' {
		host.sdk.root = sdk.cache_dir(a)
		host.sdk.source = 'W cache'
	}
	if verbosity > 1 {
		println('`sdkmanager` v${sdkmanager_version(host)} installed in "${bin}". SDK root reports "${host.sdk.root}"')
	}
}

// ensure_bundletool downloads `bundletool` into the W cache if none is found.
fn ensure_bundletool(host &env.Env, verbosity int) ! {
	a := host.allocator
	if host.bundletool() != '' {
		return
	}
	if verbosity > 0 {
		println('No `bundletool` found. Bootstrapping...')
	}
	comp := default_components(host.jdk.version(), a)['bundletool']
	dst := os.join_path(build.cache_dir(a), 'android', 'bundletool.jar', a)
	build.download_checked(comp.bootstrap_url, dst, comp.sha1_of('all'), verbosity, a) or {
		return error('failed to download `bundletool` needed for aab support: ${err.msg()}'@error)
	}
	if verbosity > 1 {
		println('`bundletool` installed in "${dst}"')
	}
}

// ensure_aapt2 downloads `aapt2` into the W cache if neither the SDK nor `AAPT2` has one.
fn ensure_aapt2(host &env.Env, verbosity int) ! {
	a := host.allocator
	if host.aapt2() != '' {
		return
	}
	if verbosity > 0 {
		println('No `aapt2` found. Bootstrapping...')
	}
	comp := default_components(host.jdk.version(), a)['aapt2']
	// https://maven.google.com/web/index.html -> com.android.tools.build -> aapt2
	uos := os.user_os().replace('macos', 'osx', a)
	url := comp.bootstrap_url.replace('[XXX]', uos, a)
	file := os.join_path_single(build.downloads_dir(a), os.file_name(url, a), a)
	build.download_checked(url, file, comp.sha1_of(uos), verbosity, a) or {
		return error('failed to download `aapt2` needed for packaging: ${err.msg()}'@error)
	}
	unpack_path := os.join_path_single(os.w_tmp_dir(a), 'aapt2_unpack', a)
	os.rmdir_all(unpack_path, a) or {}
	unzip(file, unpack_path, a)!
	dst := os.join_path(build.cache_dir(a), 'android', 'aapt2${build.dot_exe}'@(a), a)
	os.mkdir_all(os.dir(dst, a), allocator: a)!
	os.rm(dst, a) or {}
	os.cp(os.join_path_single(unpack_path, 'aapt2${build.dot_exe}'@(a), a), dst, allocator: a) or {
		return error('failed to install `aapt2${build.dot_exe}`: ${err.msg()}'@error)
	}
	$if !@os.windows {
		os.chmod(dst, 0o755)!
	}
	if verbosity > 1 {
		println('`aapt2` installed as "${dst}"')
	}
}

// unzip extracts the zip `file` to `dir`.
fn unzip(file string, dir string, a mem.Allocator) ! {
	os.mkdir_all(dir, allocator: a)!
	r := zip.new_file_reader(file, allocator: a)!
	defer {
		r.free()
	}
	r.extract_all(dir)!
}
