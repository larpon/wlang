// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.build
$import w.build.android.env
$import w.build.android.sdk
$import w.build.android.ndk

env_vars :: [22]string{
	'W_FLAGS',
	'W_ANDROID_KILL_ADB',
	'ANDROID_SERIAL',
	'ANDROID_HOME',
	'ANDROID_SDK_ROOT',
	'ANDROID_NDK_ROOT',
	'ANDROID_NDK_HOME',
	'ANDROID_AVD_HOME',
	'ANDROID_EMULATOR_HOME',
	'SDKMANAGER',
	'ADB',
	'AVDMANAGER',
	'EMULATOR',
	'BUNDLETOOL',
	'AAPT2',
	'JAVA_HOME',
	'W_EXE',
	'W_ROOT',
	'KEYSTORE_PASSWORD',
	'KEYSTORE_ALIAS_PASSWORD',
	'TERMUX_VERSION',
	'SDL_HOME',
} // env variables shown by `doctor`

pub struct DoctorInfo {
	exe_name   string
	version    string // `wlang` version and commit
	exe_path   string
	w_root     string
	base_files string // path of the package base files
	args       []string
	dot_w_file string // `.w` file in use, if any
	dot_w_args []string // flags read from `dot_w_file`
}

// doctor returns a report with useful information about the system, (useful for bug reports).
// `opt` should be resolved as far as possible (see `resolve`), `doctor` never stops on missing parts.
pub fn doctor(host &env.Env, opt &Options, info DoctorInfo) build.Report {
	a := host.allocator
	r := build.Report{}

	r.section(info.exe_name)
	r.add('Version', info.version, build.Item{})
	r.add('Path', '"${info.exe_path}"'@(a), build.Item{})
	r.add('Root', '"${info.w_root}"'@(a), build.Item{})
	r.add('Base files', '"${info.base_files}"'@(a), build.Item{
		status: if os.is_dir(info.base_files, a) { .ok } else { .error }
		remedy: if os.is_dir(info.base_files, a) { '' } else { 'the package base files are missing, reinstall W or check W_ROOT' }
	})
	r.add('Host', '${os.user_os()} ${host_arch_name()}'@(a), build.Item{})
	r.add('os.args', '${info.args}'@(a), build.Item{})

	r.section('Product')
	if info.dot_w_file != '' {
		r.add('Dot w file', '"${info.dot_w_file}"'@(a), build.Item{})
		r.add('Flags', info.dot_w_args.join(' ', a), build.Item{})
	} else {
		r.add('Dot w file', 'none', build.Item{})
	}
	r.add('Name', '"${opt.common.app_name}"'@(a), build.Item{})
	r.add('Package ID', '"${opt.common.app_id}"'@(a), build.Item{})
	r.add('Activity', '"${opt.activity_name}"'@(a), build.Item{})
	r.add('Output', '"${opt.common.output}"'@(a), build.Item{})
	r.add('Format', opt.package_format, build.Item{})
	r.add('Archs', opt.common.archs.join(', ', a), build.Item{})
	r.add('Min SDK', opt.min_sdk.str(), build.Item{})

	r.section('env')
	for name in env_vars {
		value := os.getenv(name, a) or { continue }
		shown := if name.contains('PASSWORD') { '(set)' } else { value }
		r.add(name, shown, build.Item{})
	}

	r.section('Java')
	jdk_version := host.jdk.version()
	r.add('JDK version', jdk_version, build.Item{
		status: if jdk_version == '' { .error } else { .ok }
		remedy: if jdk_version == '' { 'Please install Java JDK >= 8 or provide a valid path via JAVA_HOME' } else { '' }
	})
	r.add('JDK path', '"${host.jdk.root}"'@(a), build.Item{
		source: host.jdk.source
	})
	for tool in ['javac', 'keytool', 'jarsigner'] {
		path := host.jdk.tool(tool) or { 'N/A' }
		r.add(tool, '"${path}"'@(a), build.Item{
			status: if path == 'N/A' { .warning } else { .ok }
		})
	}
	// Try to warn about broken Java distributions like IBM's Semeru
	vendor_notice := host.jdk.jre_vendor_notice()
	if vendor_notice != '' {
		r.add('JRE', 'may be incompatible with some of the Android SDK tools needed', build.Item{
			status: .notice
			remedy: vendor_notice
		})
	}

	r.section('Android tools')
	sdkm := host.sdkmanager()
	manageable := is_manageable(host) or {
		r.add('Manageable', 'false', build.Item{
			status: .notice
			remedy: '${err.msg()}\nFor `${info.exe_name}` to control it\'s own dependencies, please update `sdkmanager` found in:\n"${sdkm}"\nor use a Java version that is compatible with your `sdkmanager`.\nYou can set the `SDKMANAGER` env variable or try your luck with `${info.exe_name} android install auto`.\nSee https://stackoverflow.com/a/61176718/1904615 for more help.'@(a)
		})
		false
	}
	if manageable {
		r.add('Manageable', 'true', build.Item{})
	}
	r.add('sdkmanager', '"${sdkm}"'@(a), build.Item{
		status: if sdkm == '' { .notice } else { .ok }
		remedy: if sdkm == '' {
			'No "sdkmanager" could be detected. You can set the `SDKMANAGER` env variable or try your luck with `${info.exe_name} android install auto`.\nSee https://stackoverflow.com/a/61176718/1904615 for more help.'@(a)
		} else {
			''
		}
	})
	if sdkm != '' {
		r.add('sdkmanager.version', '"${sdkmanager_version(host)}"'@(a), build.Item{})
	}
	r.add('avdmanager', '"${host.avdmanager()}"'@(a), build.Item{})
	r.add('emulator', '"${host.emulator()}"'@(a), build.Item{})
	r.add('adb', '"${host.adb()}"'@(a), build.Item{})
	r.add('aapt2', '"${host.aapt2()}"'@(a), build.Item{
		status: if host.aapt2() == '' { .warning } else { .ok }
		remedy: if host.aapt2() == '' { 'run `${info.exe_name} android install aapt2`'@(a) } else { '' }
	})
	r.add('bundletool', '"${host.bundletool()}"'@(a), build.Item{
		status: if host.bundletool() == '' { .notice } else { .ok }
		remedy: if host.bundletool() == '' { 'needed for AAB packages, run `${info.exe_name} android install bundletool`'@(a) } else { '' }
	})
	r.add('downloader', build.downloader_name(a), build.Item{})

	r.section('SDK')
	r.add('Path', '"${host.sdk.root}"'@(a), build.Item{
		status: if host.sdk.root == '' { .error } else { .ok }
		source: host.sdk.source
		remedy: if host.sdk.root == '' { 'Please provide a valid path via ANDROID_SDK_ROOT or run `${info.exe_name} android install auto`'@(a) } else { '' }
	})
	r.add('Writable', '${is_writable(host.sdk.root, a)}'@(a), build.Item{})
	r.add('APIs available', '${host.sdk.apis_available()}'@(a), build.Item{})
	r.add('Build-tools', '${host.sdk.build_tools_available()}'@(a), build.Item{})

	r.section('NDK')
	ndk_version := if opt.ndk_version != '' { opt.ndk_version } else { host.ndk.default_version() }
	r.add('Version', ndk_version, build.Item{
		status: if ndk_version == '' { .error } else { .ok }
		remedy: if ndk_version == '' { 'Please provide a valid path via ANDROID_NDK_ROOT or run `${info.exe_name} android install ndk`'@(a) } else { '' }
	})
	r.add('Path', '"${host.ndk.root}"'@(a), build.Item{
		source: host.ndk.source
	})
	r.add('Side-by-side', '${host.ndk.is_side_by_side()}'@(a), build.Item{})
	r.add('Versions', '${host.ndk.versions()}'@(a), build.Item{})
	if ndk_version != '' {
		if rng := ndk_api_range_or_none(host, ndk_version) {
			r.add('min API level available', rng.min.str(), build.Item{})
			r.add('max API level available', rng.max.str(), build.Item{})
		}
		r.add('clang', host.ndk.clang_version(ndk_version), build.Item{})
		apis := host.ndk.apis_by_arch(ndk_version)
		for arch in ndk.supported_archs {
			r.add(arch, '${apis[arch]}'@(a), build.Item{})
		}
	}

	r.section('Build')
	r.add('API', opt.api_level.str(), build.Item{
		status: if opt.common.is_prod && opt.api_level < sdk.play_min_target_api_level { .warning } else { .ok }
	})
	r.add('Build-tools', opt.build_tools, build.Item{})
	r.add('Signer', opt.signer, build.Item{})
	if opt.keystore != '' || opt.keystore_alias != '' {
		r.add('Keystore', '"${opt.keystore}"'@(a), build.Item{})
		r.add('Keystore alias', opt.keystore_alias, build.Item{})
	}

	r.section('Devices')
	devices := device_list(host)
	r.add('Devices', '${devices}'@(a), build.Item{})
	avd_dirs := []string{@allocator: a}
	for name in ['ANDROID_AVD_HOME', 'ANDROID_EMULATOR_HOME'] {
		if v := os.getenv(name, a) {
			avd_dirs << '${name}=${v}'@(a)
		}
	}
	avd_dirs << os.join_path(os.home_dir(a), '.android', 'avd', a)
	r.add('AVD dirs', avd_dirs.join(', ', a), build.Item{
		remedy: 'NOTE: for Google reasons, `emulator -list-avds` can list different AVDs than `avdmanager list avd -c`'
	})

	r.section('Caches')
	r.add('Path', '"${build.cache_dir(a)}"'@(a), build.Item{})

	problems := known_problems(host, opt, info.exe_name)
	if problems.len > 0 {
		r.section('Known problems')
		for p in problems {
			r.add(p.id, p.message, build.Item{
				status: .warning
				remedy: p.fix
			})
		}
	}
	return r
}

// host_arch_name returns the CPU architecture `wlang` was built for.
fn host_arch_name() string {
	$if @arch.amd64 {
		return 'amd64'
	} $else $if @arch.arm64 {
		return 'arm64'
	} $else $if @arch.arm32 {
		return 'arm32'
	} $else $if @arch.i386 {
		return 'i386'
	} $else {
		return 'unknown'
	}
}
