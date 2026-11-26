// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.build
$import w.cli

// Options are the options of Android app builds. Most fields map 1:1 to a flag of `flags_list`, see `Options.set`.
// The rest are computed by `resolve`.
pub struct Options {
	common                    build.Options
	// Deploy specifics
	device_id                 string // `auto` picks the first available device
	log                       bool // enable device logging after deployment
	log_raw                   bool // unfiltered, full device logging after deployment
	log_clear                 bool // clear the log buffer on the device before deployment
	log_tags                  []string // additional tags to include in output when using `-log`
	log_mode                  string // `tags` (default) or `pid`
	kill_adb                  bool // kill `adb` after use (`W_ANDROID_KILL_ADB`)
	uses_gfx                  bool // the program imports `gfx`
	// screenshot functionality
	screenshot                string // take a screenshot on a device and save it to /path/to/file.png or /path/to/directory
	screenshot_delay          f64 // wait for this amount of seconds before taking screenshot
	screenshot_on_log         string // wait for this string to appear in the device log before taking a screenshot
	screenshot_on_log_timeout f64 = -1.0 // timeout after this amount of seconds if the log string is not detected
	package_format            string // `apk` or `aab`
	// The main activity needs to match the Java sources, it is also needed for launching
	activity_name             string // the name of the main activity (e.g. "WActivity")
	lib_name                  string // generated from the app name, the native library is `lib<lib_name>.so`
	fixed_lib_name            bool // a plugin decides `lib_name` (its Java code loads that library)
	icon_mipmaps              bool // generate mipmap icons (xxxhdpi, xxhdpi, ...) from the icon
	libs                      []string // lib dir(s) to include in the package, the ABI is a directory name in the path
	version_code              int // `android:versionCode`
	keystore                  string // keystore file to sign the package with
	keystore_alias            string // alias in the keystore to sign the package with
	platform_dir              string // package base file overrides (e.g. "./platforms/android")
	build_tools               string // version of build-tools to use
	api_level                 int // Android API level to use (`targetSdkVersion`, `android.jar`)
	ndk_version               string // Android NDK version to use
	min_sdk                   int // `minSdkVersion`, also the API level native code is compiled for
	no_armeabi_copy           bool // do not copy the `armeabi-v7a` lib to `lib/armeabi`
	signer                    string // `w` (default) or `tool` (`apksigner`/`jarsigner`)
	dexer                     string // `w` (default) or `tool` (`d8`/`dx`)
	permissions               []string // extra `uses-permission` entries of the manifest
	features                  []string // extra `uses-feature` entries of the manifest
	// Defaults (allows for runtime redefinition)
	default_package_id        string // reserved for defining the default package id at runtime
	default_activity_name     string // reserved for defining the default activity_name at runtime
	allocator                 mem.Allocator
}

// flags_list returns the flags of Android app builds, without the ones of `build.flags_list`.
pub fn flags_list(a mem.Allocator) []cli.Flag {
	out := []cli.Flag{@allocator: a}
	for f in android_flags {
		out << f
	}
	return out
}

// all_flags returns the flags of `build.flags_list` and `flags_list`.
pub fn all_flags(a mem.Allocator) []cli.Flag {
	out := build.flags_list(a)
	for f in android_flags {
		out << f
	}
	return out
}

android_flags :: [29]cli.Flag{
	cli.Flag{name: 'device', kind: .value, help: 'deploy to device <id>, `auto` uses the first available'},
	cli.Flag{name: 'log', kind: .toggle, help: 'enable device logging after deployment'},
	cli.Flag{name: 'log-raw', kind: .toggle, help: 'enable unfiltered, full device logging after deployment'},
	cli.Flag{name: 'log-clear', kind: .toggle, help: 'clear the log buffer on the device before deployment'},
	cli.Flag{name: 'log-tag', kind: .list, help: 'additional tags to include in output when using `-log`'},
	cli.Flag{name: 'log-mode', kind: .value, help: '`tags` (default) or `pid` (API >= 24 devices)', complete: 'tags|pid'},
	cli.Flag{name: 'screenshot', kind: .value, help: 'take a screenshot on a device and save it to /path/to/file.png or /path/to/directory', complete: '*.png'},
	cli.Flag{name: 'screenshot-delay', kind: .value, help: 'wait for this amount of seconds before taking screenshot'},
	cli.Flag{name: 'screenshot-on-log', kind: .value, help: 'wait for this string to appear in the device log before taking a screenshot'},
	cli.Flag{name: 'screenshot-on-log-timeout', kind: .value, help: 'timeout after this amount of seconds if `-screenshot-on-log` string is not detected'},
	cli.Flag{name: 'package', kind: .value, help: 'app package format, `apk` or `aab`', complete: 'apk|aab'},
	cli.Flag{name: 'package-id', kind: .value, help: 'Android name of `-app-id` (e.g. "org.company.app")'},
	cli.Flag{name: 'activity-name', kind: .value, help: 'the name of the main activity (e.g. "WActivity")'},
	cli.Flag{name: 'icon-mipmaps', kind: .toggle, help: 'generate app mipmap (xxxhdpi etc.) icons from `-icon`'},
	cli.Flag{name: 'libs', kind: .list, help: 'lib dir(s) to include in build', complete: 'dirs'},
	cli.Flag{name: 'version-code', kind: .value, help: 'build version code (android:versionCode)'},
	cli.Flag{name: 'version-name', kind: .value, help: 'Android name of `-app-version` (android:versionName)'},
	cli.Flag{name: 'keystore', kind: .value, help: 'use this keystore file to sign the package', complete: 'files'},
	cli.Flag{name: 'keystore-alias', kind: .value, help: 'use this keystore alias from the keystore file to sign the package'},
	cli.Flag{name: 'platform-dir', kind: .value, help: 'package base file overrides path (e.g. "./platforms/android")', complete: 'dirs'},
	cli.Flag{name: 'build-tools', kind: .value, help: 'version of build-tools to use'},
	cli.Flag{name: 'api', kind: .value, help: 'Android API level to use'},
	cli.Flag{name: 'ndk', kind: .value, help: 'Android NDK version to use'},
	cli.Flag{name: 'min-sdk', kind: .value, help: 'minimum SDK version (android:minSdkVersion)'},
	cli.Flag{name: 'no-armeabi-copy', kind: .toggle, help: 'do not copy the armeabi-v7a lib to lib/armeabi'},
	cli.Flag{name: 'signer', kind: .value, help: '`w` (default) or `tool` (apksigner/jarsigner)', complete: 'w|tool'},
	cli.Flag{name: 'dexer', kind: .value, help: '`w` (default) or `tool` (d8/dx) to convert Java classes to dex', complete: 'w|tool'},
	cli.Flag{name: 'permission', kind: .list, help: 'add a `uses-permission` to the manifest'},
	cli.Flag{name: 'feature', kind: .list, help: 'add a `uses-feature` to the manifest'},
} // flags of Android app builds

// is_flag returns `true` if `name` is a flag of `flags_list`.
pub fn is_flag(name string) bool {
	for f in android_flags {
		if f.name == name {
			return true
		}
	}
	return false
}

// make_options returns `Options` with defaults.
pub fn make_options(a mem.Allocator) Options {
	alloc :: __pick_allocator(a, context.@allocator)
	return Options{
		common:                build.make_options(alloc)
		log_tags:              []string{@allocator: alloc}
		libs:                  []string{@allocator: alloc}
		permissions:           []string{@allocator: alloc}
		features:              []string{@allocator: alloc}
		signer:                'w'
		dexer:                 'w'
		default_package_id:    default_package_id
		default_activity_name: default_activity_name
		allocator:             alloc
	}
}

// set sets the option of the flag `name` (of `all_flags`) to `value`. List flags append `value` once.
pub fn (o &Options) set(name string, value string) ! {
	if o.common.set(name, value)! {
		return
	}
	a := o.allocator
	match name {
		'device' {
			o.device_id = value.clone(a)
		}
		'log' {
			o.log = true
		}
		'log-raw' {
			o.log_raw = true
		}
		'log-clear' {
			o.log_clear = true
		}
		'log-tag' {
			build.append_once(&o.log_tags, value, a)
		}
		'log-mode' {
			if value !in ['tags', 'pid'] {
				return error('flag `-log-mode` needs `tags` or `pid`, not `${value}`'@error)
			}
			o.log_mode = value.clone(a)
		}
		'screenshot' {
			o.screenshot = value.clone(a)
		}
		'screenshot-delay' {
			o.screenshot_delay = value.f64()
		}
		'screenshot-on-log' {
			o.screenshot_on_log = value.clone(a)
		}
		'screenshot-on-log-timeout' {
			o.screenshot_on_log_timeout = value.f64()
		}
		'package' {
			if value !in ['apk', 'aab'] {
				return error('flag `-package` needs `apk` or `aab`, not `${value}`'@error)
			}
			o.package_format = value.clone(a)
		}
		'package-id' {
			o.common.app_id = value.clone(a)
		}
		'activity-name' {
			o.activity_name = value.clone(a)
		}
		'icon-mipmaps' {
			o.icon_mipmaps = true
		}
		'libs' {
			build.append_once(&o.libs, value, a)
		}
		'version-code' {
			if !value.is_int() {
				return error('flag `-version-code` needs a number, not `${value}`'@error)
			}
			o.version_code = value.int()
		}
		'version-name' {
			o.common.version = value.clone(a)
		}
		'keystore' {
			o.keystore = value.clone(a)
		}
		'keystore-alias' {
			o.keystore_alias = value.clone(a)
		}
		'platform-dir' {
			o.platform_dir = value.clone(a)
		}
		'build-tools' {
			o.build_tools = value.clone(a)
		}
		'api' {
			if !value.is_int() {
				return error('flag `-api` needs an API level number, not `${value}`'@error)
			}
			o.api_level = value.int()
		}
		'ndk' {
			o.ndk_version = value.clone(a)
		}
		'min-sdk' {
			if !value.is_int() {
				return error('flag `-min-sdk` needs an API level number, not `${value}`'@error)
			}
			o.min_sdk = value.int()
		}
		'no-armeabi-copy' {
			o.no_armeabi_copy = true
		}
		'signer' {
			if value !in ['w', 'tool'] {
				return error('flag `-signer` needs `w` or `tool`, not `${value}`'@error)
			}
			o.signer = value.clone(a)
		}
		'dexer' {
			if value !in ['w', 'tool'] {
				return error('flag `-dexer` needs `w` or `tool`, not `${value}`'@error)
			}
			o.dexer = value.clone(a)
		}
		'permission' {
			build.append_once(&o.permissions, value, a)
		}
		'feature' {
			build.append_once(&o.features, value, a)
		}
		else {
			return error('unknown Android app flag `-${name}`'@error)
		}
	}
}

// resolve_output sets `output` and `package_format` from what `input` and `output` contain.
pub fn (o &Options) resolve_output() {
	a := o.allocator
	input_ext := build.file_ext(o.common.input, a)
	output_ext := build.file_ext(o.common.output, a)
	// Infer from input, if a package file: wlang -os android run <input package file>
	if input_ext in ['apk', 'aab'] {
		o.common.output = o.common.input
		o.package_format = input_ext
		return
	}
	// Infer from output, if a package file: wlang -os android -o <output package file> <input path>
	if output_ext in ['apk', 'aab'] {
		o.package_format = output_ext
		return
	}
	// Generate from defaults: wlang -os android [-o <output>] <input>
	default_file_name := build.file_name_of(o.common.app_name, a)
	output_file := ''
	if o.common.output != '' {
		if output_ext != '' && !os.is_dir(o.common.output, a) {
			output_file = o.common.output.all_before_last('.${output_ext}'@(a), a)
		} else {
			output_file = os.join_path_single(o.common.output.trim_right('/\\', a), default_file_name, a)
		}
	} else {
		output_file = default_file_name
	}
	if o.package_format == '' {
		o.package_format = 'apk'
	}
	o.common.output = '${output_file}.${o.package_format}'@(a)
}

// ensure_launch_fields sets app id and `activity_name` to the defaults if they are blank.
// NOTE: deployment needs both
pub fn (o &Options) ensure_launch_fields() {
	if o.common.app_id == '' {
		o.common.app_id = o.default_package_id
	}
	if o.activity_name == '' {
		o.activity_name = o.default_activity_name
	}
}

// verbose prints `msg` to STDOUT if verbosity level is >= `verbosity_level`.
pub fn (o &Options) verbose(verbosity_level int, msg string) {
	o.common.verbose(verbosity_level, msg)
}
