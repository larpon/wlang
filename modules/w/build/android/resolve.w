// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import semver
$import term.message
$import w.build
$import w.build.android.env
$import w.build.android.sdk
$import w.build.android.ndk

java_keywords :: [53]string{
	'abstract',
	'assert',
	'boolean',
	'break',
	'byte',
	'case',
	'catch',
	'char',
	'class',
	'const',
	'continue',
	'default',
	'do',
	'double',
	'else',
	'enum',
	'extends',
	'final',
	'finally',
	'float',
	'for',
	'goto',
	'if',
	'implements',
	'import',
	'instanceof',
	'int',
	'interface',
	'long',
	'native',
	'new',
	'package',
	'private',
	'protected',
	'public',
	'return',
	'short',
	'static',
	'strict',
	'super',
	'switch',
	'synchronized',
	'this',
	'throw',
	'throws',
	'transient',
	'try',
	'void',
	'volatile',
	'while',
	'strictfp',
	'true',
	'false',
} // vab's list plus `strictfp`, `true`, `false`

// check_essentials checks that the work environment has all needed dependencies and meet all required needs.
// It prints what is missing and returns `false` if something is.
pub fn check_essentials(host &env.Env, exe_name string) bool {
	ok := true
	// Validate Java requirements
	if !host.jdk.is_found() {
		eprintln('No Java install(s) could be detected')
		eprintln('Please install Java JDK >= 8 or provide a valid path via JAVA_HOME')
		ok = false
	} else {
		keytool := host.jdk.tool('keytool') or {
			eprintln('Warning: could not locate `keytool`: ${err.msg()}')
			''
		}
		if keytool == '' {
			eprintln('${exe_name} will not be able to sign any packages with `-signer tool`.')
			javac := host.jdk.tool('javac') or { '' }
			if javac != '' {
				eprintln('It looks like you have a Java compiler (${javac}) but no `keytool`')
				eprintln('you probably have Java JRE installed but no JDK.')
			}
			eprintln('Please install Java JDK >= 8 or provide a valid path via JAVA_HOME')
		}
	}
	// Validate Android SDK requirements
	if !host.sdk.is_found() {
		eprintln('No Android SDK could be detected.')
		eprintln('Please provide a valid path via ANDROID_SDK_ROOT')
		eprintln('or run `${exe_name} android install auto`')
		ok = false
	}
	// Validate Android NDK requirements
	if !host.ndk.is_found() {
		eprintln('No Android NDK could be detected.')
		eprintln('Please provide a valid path via ANDROID_NDK_ROOT')
		eprintln('or run `${exe_name} android install ndk`')
		ok = false
	}
	return ok
}

// resolve tries to resolve `opt` against `host` in a balance so everything works optimally weighted against the best
// user experience. It returns an error for things that can not be fixed by falling back to defaults.
pub fn resolve(opt &Options, host &env.Env, exe_name string) ! {
	a := opt.allocator
	// Validate SDK API level
	api_level := host.sdk.default_api_level()
	if api_level == 0 {
		return error('No Android API levels could be detected in the SDK.\nIf the SDK is working and writable, new platforms can be installed with:\n`${exe_name} android install "platforms;android-<API LEVEL>"`\nYou can set a custom SDK with the ANDROID_SDK_ROOT env variable'@error)
	}
	if opt.api_level != 0 {
		// Set user requested API level
		if host.sdk.has_api(opt.api_level) {
			api_level = opt.api_level
		} else {
			message.println(.notice, 'The requested Android API level "${opt.api_level}" is not available in the SDK.'@(a))
			message.println(.notice, 'Falling back to default "${api_level}"'@(a))
		}
	}
	if api_level < sdk.min_supported_api_level {
		return error('Android API level "${api_level}" is less than the supported level (${sdk.min_supported_api_level}).\nA compatible version can be installed with `${exe_name} android install "platforms;android-${sdk.min_supported_api_level}"`'@error)
	}
	opt.api_level = api_level

	// Validate build-tools version
	build_tools_version := host.sdk.default_build_tools_version()
	if opt.build_tools != '' {
		if host.sdk.has_build_tools(opt.build_tools) {
			build_tools_version = opt.build_tools
		} else {
			message.println(.notice, 'Android build-tools version "${opt.build_tools}" is not available in SDK.'@(a),
				details: '(It can be installed with `${exe_name} android install "build-tools;${opt.build_tools}"`)\nFalling back to default ${build_tools_version}'@(a)
			)
		}
	}
	if build_tools_version == '' {
		return error('No known Android build-tools version(s) could be detected in the SDK.\nA compatible version can be installed with `${exe_name} android install "build-tools;${sdk.min_supported_build_tools_version}"`'@error)
	}
	opt.build_tools = build_tools_version

	// Validate NDK version
	ndk_version := host.ndk.default_version()
	if ndk_version == '' {
		return error('No Android NDK versions could be detected.\nIf the SDK is working and writable, new NDK versions can be installed with:\n`${exe_name} android install "ndk;<NDK VERSION>"`\nThe minimum supported NDK version is "${ndk.min_supported_version()}"'@error)
	}
	if opt.ndk_version != '' {
		// Set user requested NDK version
		if host.ndk.has_version(opt.ndk_version) {
			ndk_version = opt.ndk_version
		} else {
			message.println(.notice, 'Android NDK version "${opt.ndk_version}" could not be found.'@(a),
				details: 'If the SDK is working and writable, new NDK versions can be installed with:\n`${exe_name} android install "ndk;<NDK VERSION>"`\nThe minimum supported NDK version is "${ndk.min_supported_version()}"'@(a)
			)
			message.println(.notice, 'Falling back to default ${ndk_version}'@(a))
		}
	}
	opt.ndk_version = ndk_version

	if opt.min_sdk == 0 {
		opt.min_sdk = default_min_sdk.int()
	}
	// Resolve NDK vs. SDK available platforms
	if r := ndk_api_range_or_none(host, opt.ndk_version) {
		if opt.min_sdk < r.min {
			message.println(.notice, 'Raising the minimum SDK version to "${r.min}"'@(a),
				details: 'NDK "${opt.ndk_version}" has no libraries below API level ${r.min} (min_sdk was ${opt.min_sdk}).'@(a)
			)
			opt.min_sdk = r.min
		}
		if opt.min_sdk > r.max {
			return error('The minimum SDK version ${opt.min_sdk} is higher than the highest API level (${r.max}) of NDK "${opt.ndk_version}".'@error)
		}
	}
	if opt.min_sdk > opt.api_level {
		return error('The minimum SDK version ${opt.min_sdk} is higher than the Android API level ${opt.api_level}.\nUse `-api <level>` with an installed level >= ${opt.min_sdk} or install one with `${exe_name} android install "platforms;android-${opt.min_sdk}"`'@error)
	}

	// Java package ids/names are integrated hard into the eco-system
	if opt.common.app_name == '' {
		opt.common.app_name = default_app_name
	}
	if !opt.fixed_lib_name {
		opt.lib_name = build.lib_name_of(opt.common.app_name, a)
	}

	archs := []string{@allocator: a}
	for arch in opt.common.archs {
		for part in arch.split(',', a) {
			name := part.trim_space(a)
			if name == '' {
				continue
			}
			abi := arch_to_abi(name) or {
				return error('arch "${name}" is not a supported Android CPU architecture, use any of ${ndk.supported_archs} or arm64, arm32, i386, amd64'@error)
			}
			if abi !in archs {
				archs << abi
			}
		}
	}
	// Compile sources for all Android archs if no valid archs found
	if archs.len == 0 {
		for abi in ndk.supported_archs {
			archs << abi
		}
		opt.verbose(2, 'Setting all architectures: ${archs}'@(a))
	}
	opt.common.archs = archs

	// Nice to know since it triggers implicit deployment/running (convenient for troubleshooting).
	android_serial := os.getenv('ANDROID_SERIAL', a) or { '' }
	if opt.device_id == '' && android_serial != '' {
		opt.device_id = android_serial
		message.println(.notice, 'Using device "${opt.device_id}" from ANDROID_SERIAL env variable'@(a))
	}
	if os.getenv('W_ANDROID_KILL_ADB', a) or { '' } != '' {
		opt.kill_adb = true
	}
}

fn ndk_api_range_or_none(host &env.Env, version string) ?ndk.ApiRange {
	r := host.ndk.api_range(version) or { return none }
	return r
}

// validate_env checks that `opt` and `host` meet all runtime requirements of a build.
pub fn validate_env(opt &Options, host &env.Env, exe_name string) ! {
	a := opt.allocator
	// Validate JDK
	jdk_version := host.jdk.version()
	if jdk_version == '' {
		return error('No Java JDK install(s) could be detected.\nPlease install Java JDK >= 8 or provide a valid path via `JAVA_HOME`'@error)
	}
	jdk := semver.coerce(jdk_version, a) or {
		return error('could not read the Java JDK version "${jdk_version}" as a semantic version: ${err.msg()}'@error)
	}
	if jdk < semver.version(1, 8, 0) {
		// Some Android tools like `sdkmanager` in cmdline-tools;1.0 only worked with Java 8 JDK (1.8.x).
		// (Absolute mess, yes)
		return error('Java JDK version ${jdk_version} is not supported.\nPlease install Java JDK >= 8 or provide a valid path via `JAVA_HOME`'@error)
	}

	// Validate build-tools
	if semver.is_valid(opt.build_tools) {
		bt := build.semver_of(opt.build_tools, a)
		if bt < build.semver_of(sdk.min_supported_build_tools_version, a) {
			// Some Android tools we need like `apksigner` is currently only available with build-tools >= 24.0.3.
			// (Absolute mess, yes)
			return error('Android build-tools version "${opt.build_tools}" is not supported by ${exe_name}.\nInstall a build-tools version >= ${sdk.min_supported_build_tools_version} (run `${exe_name} android install build-tools` to install the default version).\nYou can see available build-tools with `${exe_name} android list build-tools`.\nTo use a specific version you can use `${exe_name} -build-tools "<version>"`.'@error)
		}
	} else {
		// Not blank but not a recognized format (x.y.z)
		// NOTE It *might* be a SDK managed by the system package manager (apt, pacman etc.) - so we warn about it and go on...
		message.println(.notice, 'Android build-tools version "${opt.build_tools}" is unknown to ${exe_name}, things might not work as expected.'@(a))
	}

	// Validate Android NDK requirements
	// The NDK version is sniffed from the directory it resides in (which can be anything)
	// So we only report back if the version can be read
	if semver.is_valid(opt.ndk_version) {
		if build.semver_of(opt.ndk_version, a) < semver.version(21, 1, 0) {
			return error('Android NDK >= 21.1.x is currently needed. "${opt.ndk_version}" is too low.\nPlease provide a valid path via ANDROID_NDK_ROOT\nor run `${exe_name} android install "ndk;<version>"`'@error)
		}
	} else {
		message.println(.notice, 'Android NDK version could not be validated from "${opt.ndk_version}"'@(a),
			details: 'The NDK is not guaranteed to be compatible with ${exe_name}'@(a)
		)
	}

	// API level
	if opt.api_level < host.sdk.default_api_level() {
		message.println(.notice, 'Android API level ${opt.api_level} is less than the default level (${host.sdk.default_api_level()}).'@(a))
	}
	if opt.common.is_prod && opt.api_level < sdk.play_min_target_api_level {
		message.eprintln(.warning, 'Android API level ${opt.api_level} is below the target level Google Play requires for new apps (${sdk.play_min_target_api_level}).'@(a),
			details: 'Install a newer platform with `${exe_name} android install "platforms;android-${sdk.play_min_target_api_level}"` and build with `-api ${sdk.play_min_target_api_level}`'@(a)
		)
	}
	// AAB format
	if opt.package_format == 'aab' && host.bundletool() == '' {
		return error('The tool `bundletool` is needed for AAB package building and deployment.\nPlease install bundletool manually and provide a path to it via BUNDLETOOL\nor run `${exe_name} android install bundletool`'@error)
	}
	if host.aapt2() == '' {
		return error('The tool `aapt2` is needed for package building.\nPlease install aapt2 manually and provide a path to it via AAPT2\nor run `${exe_name} android install aapt2`'@error)
	}
}

// check_package_id returns an error if `id` is not a valid Android package id.
// https://developer.android.com/studio/build/application-id
// https://stackoverflow.com/a/39331217
// https://gist.github.com/rishabhmhjn/8663966
pub fn check_package_id(id string) ! {
	a := context.temp_allocator
	raw_segments := id.split('.', a)
	if '' in raw_segments {
		// no empty (a..b.c) segments
		return error('"${id}" has one or more empty segments'@error)
	}
	if raw_segments.len < 2 {
		// No top-level names
		return error('"${id}" has too few segments'@error)
	}
	first := raw_segments[0]
	first_char := first[0]
	if first_char.is_digit() {
		// 1st segment can't start with a digit
		return error('first segment in "${id}" can not start with a digit'@error)
	}
	if !(first_char >= `a` && first_char <= `z`) {
		// 1st segment can't start with any other than a small letter
		return error('first segment in "${id}" should start with a small letter'@error)
	}
	// segment can't be a java keyword
	for segment in raw_segments {
		if segment in java_keywords {
			return error('"${segment}" in "${id}" is a keyword'@error)
		}
	}
	last := raw_segments[raw_segments.len - 1]
	is_all_digits := true
	for c in last {
		if !c.is_digit() {
			is_all_digits = false
			break
		}
	}
	if is_all_digits {
		// Last segment can't be all digits
		return error('"${id}" last segment can not be all digits'@error)
	}
	for segment in raw_segments {
		for c in segment {
			// is not [a-z0-9_]
			if !((c >= `a` && c <= `z`) || (c >= `0` && c <= `9`) || c == `_`) {
				return error('"${[c].bytestr()}" in "${id}" is not allowed'@error)
			}
		}
	}
}

// check_no_developer_team_package_id returns an error if `package_id` is the same as `default_id` or in the
// namespace of `default_package_id`.
pub fn check_no_developer_team_package_id(package_id string, default_id string) ! {
	if package_id.starts_with(default_package_id) {
		return error('Do not deploy to app stores using the default package id namespace ("${default_package_id}.*")\nYou can set your own package ID with the -package-id flag'@error)
	}
	if package_id == default_id {
		return error('Do not deploy to app stores using the default package id "${default_id}"\nYou can set your own package ID with the -package-id flag'@error)
	}
}
