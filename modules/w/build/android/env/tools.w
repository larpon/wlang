// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import os
$import w.build
$import w.build.android.sdk

// Possible locations of the `sdkmanager` tool, relative to the SDK root.
// https://stackoverflow.com/a/61176718
possible_relative_to_sdk_sdkmanager_paths :: [4]string{
	'cmdline-tools/latest/bin', 'tools/latest/bin',
	'cmdline-tools/tools/bin', 'tools/bin',
} // `/` is replaced by platform path separator

// cmdline_tools_tool returns the path of the `cmdline-tools` program `name` (`sdkmanager` or `avdmanager`) or an
// empty string. It looks at the env variable `env_name`, the W cache, `PATH` and the known places in the SDK.
fn (e &Env) cmdline_tools_tool(name string, env_name string) string {
	a := e.allocator
	exe := '${name}${build.dot_bat}'@(a)
	from_env := build.env_path(env_name, a)
	if from_env != '' && build.is_runnable(from_env, a) {
		return from_env
	}
	// Check in cache
	cache := sdk.cache_dir(a)
	for version in ['3.0', '2.1', 'tools'] {
		p := os.join_path(cache, 'cmdline-tools', version, 'bin', exe, a)
		if build.is_runnable(p, a) {
			return p
		}
	}
	for version in build.ls_dirs_version_sorted(os.join_path_single(cache, 'cmdline-tools', a), a) {
		p := os.join_path(cache, 'cmdline-tools', version, 'bin', exe, a)
		if build.is_runnable(p, a) {
			return p
		}
	}
	// Try if one is in PATH
	in_path := os.find_abs_path_of_executable(exe, a) or { '' }
	if in_path != '' {
		return in_path
	}
	// Try detecting it in the SDK. The versioned `cmdline-tools/<version>/bin` dirs are tried before the legacy
	// `tools/bin`, which is often still installed but only works with Java 8.
	if e.sdk.root != '' {
		legacy := ''
		for relative_path in possible_relative_to_sdk_sdkmanager_paths {
			p := os.join_path(e.sdk.root, relative_path.replace('/', os.c_path_separator, a), exe, a)
			if build.is_runnable(p, a) {
				if relative_path == 'tools/bin' {
					legacy = p
					continue
				}
				return p
			}
		}
		for version_dir in build.ls_dirs_version_sorted(os.join_path_single(e.sdk.root, 'cmdline-tools', a), a) {
			if !build.is_version(version_dir) {
				continue
			}
			p := os.join_path(e.sdk.root, 'cmdline-tools', version_dir, 'bin', exe, a)
			if build.is_runnable(p, a) {
				return p
			}
		}
		return legacy
	}
	return ''
}

// sdkmanager returns the full path to the `sdkmanager` tool, if found. An empty string otherwise.
pub fn (e &Env) sdkmanager() string {
	return e.cmdline_tools_tool('sdkmanager', 'SDKMANAGER')
}

// avdmanager returns the full path to the `avdmanager` tool, if found. An empty string otherwise.
// It's often found next to `sdkmanager`.
pub fn (e &Env) avdmanager() string {
	return e.cmdline_tools_tool('avdmanager', 'AVDMANAGER')
}

// emulator returns the full path to the `emulator` tool, if found. An empty string otherwise.
pub fn (e &Env) emulator() string {
	a := e.allocator
	from_env := build.env_path('EMULATOR', a)
	if from_env != '' && build.is_runnable(from_env, a) {
		return from_env
	}
	if e.sdk.root != '' {
		p := os.join_path(e.sdk.root, 'emulator', 'emulator${build.dot_exe}', a)
		if build.is_runnable(p, a) {
			return p
		}
	}
	return os.find_abs_path_of_executable('emulator${build.dot_exe}', a) or { '' }
}

// adb returns the full path to the `adb` tool, if found. An empty string otherwise.
pub fn (e &Env) adb() string {
	a := e.allocator
	from_env := build.env_path('ADB', a)
	if from_env != '' && os.exists(from_env, a) {
		return from_env
	}
	if e.sdk.root != '' {
		p := os.join_path(e.sdk.root, 'platform-tools', 'adb${build.dot_exe}', a)
		if os.exists(p, a) {
			return p
		}
	}
	return os.find_abs_path_of_executable('adb${build.dot_exe}', a) or { '' }
}

// bundletool returns the full path to `bundletool.jar` (run with `java -jar`), if found. An empty string otherwise.
pub fn (e &Env) bundletool() string {
	a := e.allocator
	from_env := build.env_path('BUNDLETOOL', a)
	if from_env != '' && os.exists(from_env, a) {
		return from_env
	}
	p := os.join_path(build.cache_dir(a), 'android', 'bundletool.jar', a)
	if os.exists(p, a) {
		return p
	}
	return ''
}

// aapt2 returns the full path to `aapt2`: `AAPT2`, the newest build-tools with one, or the W cache.
// An empty string if none is found.
pub fn (e &Env) aapt2() string {
	a := e.allocator
	from_env := build.env_path('AAPT2', a)
	if from_env != '' && os.exists(from_env, a) {
		return from_env
	}
	for version in e.sdk.build_tools_available() {
		p := e.sdk.build_tool(version, 'aapt2', false)
		if build.is_runnable(p, a) {
			return p
		}
	}
	p := os.join_path(build.cache_dir(a), 'android', 'aapt2${build.dot_exe}'@(a), a)
	if build.is_runnable(p, a) {
		return p
	}
	return ''
}
