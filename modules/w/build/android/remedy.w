// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import semver
$import term.message
$import w.build
$import w.build.android.env
$import w.build.android.sdk

// Problem is a known problem of the Android eco-system, with a fix.
pub struct Problem {
	id      string
	message string
	fix     string
}

// known_problems returns the known problems that match the setup in `host` and `opt`. They are checked before
// builds (to warn early) and by `doctor`.
pub fn known_problems(host &env.Env, opt &Options, exe_name string) []Problem {
	a := host.allocator
	out := []Problem{@allocator: a}
	if opt.api_level >= 35 {
		if semver.is_valid(opt.build_tools) {
			if build.semver_of(opt.build_tools, a) < semver.version(34, 0, 0) {
				out << build_tools_api_35_problem(opt, exe_name, a)
			}
		}
	}
	if opt.package_format == 'aab' && host.bundletool() == '' {
		out << Problem{
			id:      'bundletool'
			message: 'The tool `bundletool` is needed for AAB package building and deployment.'
			fix:     'Please install bundletool manually and provide a path to it via BUNDLETOOL\nor run `${exe_name} android install bundletool`'@(a)
		}
	}
	if opt.common.is_prod && opt.api_level > 0 && opt.api_level < sdk.play_min_target_api_level {
		out << Problem{
			id:      'play-target-api'
			message: 'Google Play requires new apps to target API level ${sdk.play_min_target_api_level} or higher.'@(a)
			fix:     'Install a newer platform with `${exe_name} android install "platforms;android-${sdk.play_min_target_api_level}"` and build with `-api ${sdk.play_min_target_api_level}`'@(a)
		}
	}
	return out
}

// build_tools_api_35_problem returns the problem of build-tools < 34 with API level >= 35.
fn build_tools_api_35_problem(opt &Options, exe_name string, a mem.Allocator) Problem {
	build_tools_version := '34.0.0'
	symptoms_aab := "\taapt2 E 10-15 19:10:38 93691 93691 LoadedArsc.cpp:96] RES_TABLE_TYPE_TYPE entry offsets overlap actual entry data.\n\taapt2 E 10-15 19:10:38 93691 93691 ApkAssets.cpp:500] Failed to load 'resources.arsc' in APK '.../platforms/android-35/android.jar'."
	symptoms_apk := "\taapt E 10-15 18:51:31 89712 89712] Entry offset at index 1335 points outside the Type's boundaries\n\t.../AndroidManifest.xml:13: error: Error: No resource found that matches the given name (at 'theme' with value '@android:style/Theme.NoTitleBar.Fullscreen').\n\t.../res/values/styles.xml:4: error: Error retrieving parent for item: No resource found that matches the given name 'android:Theme.Holo.Light.DarkActionBar'."
	symptoms := if opt.package_format == 'aab' { symptoms_aab } else { symptoms_apk }
	return Problem{
		id:      'build-tools-api-35'
		message: 'Using build-tools < ${build_tools_version} with Android API level >= ${opt.api_level} is known to cause package build errors'@(a)
		fix:     'Symptoms:\n${symptoms}\nIt can usually be fixed by installing and using build-tools >= ${build_tools_version}\nTry:\n\t${exe_name} android install "build-tools;${build_tools_version}"\n\t${exe_name} -build-tools "${build_tools_version}" ...'@(a)
	}
}

// problems_in_output returns the known problems whose symptoms are in the tool `output` of a failed step.
pub fn problems_in_output(output string, opt &Options, exe_name string, a mem.Allocator) []Problem {
	out := []Problem{@allocator: a}
	if output.contains('RES_TABLE_TYPE_TYPE entry offsets overlap')
		|| output.contains('points outside the Type\'s boundaries') {
		out << build_tools_api_35_problem(opt, exe_name, a)
	}
	if output.contains('ALooper_pollAll') && output.contains('unavailable') {
		// From the vab-sdl CI: "Cure symptom: `error: 'ALooper_pollAll' is unavailable: obsoleted in Android 1 ...`"
		out << Problem{
			id:      'alooper-pollall'
			message: '`ALooper_pollAll` is obsolete in newer NDKs, the C code (e.g. an old SDL version) still uses it.'
			fix:     'Install an older NDK that matches the library version, e.g. `${exe_name} android install "ndk;25.1.8937393"` and build with `-ndk 25.1.8937393`, or update the library.'@(a)
		}
	}
	if output.contains('INSTALL_FAILED_UPDATE_INCOMPATIBLE') {
		out << Problem{
			id:      'update-incompatible'
			message: 'The app on the device is signed with another key.'
			fix:     'Uninstall it first: `adb uninstall ${opt.common.app_id}`. W keeps its debug keystore in the cache dir so the key stays the same between builds and reboots.'@(a)
		}
	}
	if output.contains('INSTALL_FAILED_NO_MATCHING_ABIS') {
		out << Problem{
			id:      'no-matching-abis'
			message: 'The package has no native code for the CPU architecture of the device.'
			fix:     'Build for the architecture of the device with `-arch` (built: ${opt.common.archs}).'@(a)
		}
	}
	if output.contains('INSTALL_FAILED_OLDER_SDK') {
		out << Problem{
			id:      'older-sdk'
			message: 'The device has an API level lower than the minimum SDK version of the app (${opt.min_sdk}).'@(a)
			fix:     'Make sure the device has an API level >= the minimum SDK version used to build the app, or build with a lower `-min-sdk`.'
		}
	}
	if output.contains('UnsatisfiedLinkError') || output.contains('dlopen failed') {
		out << Problem{
			id:      'unsatisfied-link'
			message: 'The app could not load its native library.'
			fix:     'Check that `lib${opt.lib_name}.so` is built for the architecture of the device and that all libraries it needs are packaged (`-libs`). The crash log lists the missing symbol or library.'@(a)
		}
	}
	if output.contains('invalid CEN header') {
		out << Problem{
			id:      'zip64'
			message: 'Java could not read a ZIP64 archive (a bug of Java <= 8 and Java 20).'
			fix:     'Use another JDK (11, 17 or 21) via JAVA_HOME.'
		}
	}
	if output.contains('UnsupportedClassVersionError') || output.contains('javax/xml/bind') {
		out << Problem{
			id:      'sdkmanager-java'
			message: 'The `sdkmanager` used does not work with the Java version used.'
			fix:     'Use the `sdkmanager` of a recent `cmdline-tools` (set SDKMANAGER) or run `${exe_name} android install cmdline-tools`.\nSee https://stackoverflow.com/a/61176718/1904615 for more help.'@(a)
		}
	}
	return out
}

// print_problems_in_output notifies of known errors and mismatches of various Android SDK/NDK bugs, if detected.
pub fn print_problems_in_output(output string, opt &Options, exe_name string, a mem.Allocator) {
	for p in problems_in_output(output, opt, exe_name, a) {
		message.println(.notice, p.message, details: p.fix)
	}
}
