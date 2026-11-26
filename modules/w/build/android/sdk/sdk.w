// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.build

pub min_supported_api_level :: 21 // lowest `platforms;android-<N>` W supports
pub min_supported_build_tools_version :: '26.0.2' // `apksigner` is only in build-tools >= 24.0.3
pub play_min_target_api_level :: 35 // Google Play rejects new apps targeting a lower API level (a moving target)

// SDK is the Android SDK found on the host. `root` is empty if no SDK is found.
pub struct SDK {
	root      string
	source    string // how `root` was found: env variable, default path, ...
	allocator mem.Allocator
}

// possible_sdk_paths returns the default locations of the SDK on the host.
// https://stackoverflow.com/a/47630714/1904615
//
// NOTE vab could not make these `const`s, on some platforms/setups it interfered with the bootstrapping
// process that detects the const `default_api_level = ...` (https://github.com/vlang/vab/issues/244).
// W has no module globals here, the note is kept for history of the paths.
fn possible_sdk_paths(a mem.Allocator) []string {
	home := os.home_dir(a)
	paths := []string{@allocator: a}
	// Detect OS type at run-time - in case we're in some exotic environment
	uos := os.user_os()
	if uos == 'windows' {
		local_app_data := os.getenv('LOCALAPPDATA', a) or { '' }
		if local_app_data != '' {
			paths << os.join_path(local_app_data, 'Android', 'sdk', a)
		}
		paths << os.join_path(home, 'AppData', 'Local', 'Android', 'sdk', a)
	} else if uos == 'macos' {
		paths << os.join_path(home, 'Library', 'Android', 'sdk', a)
	} else if uos == 'linux' {
		paths << os.join_path(home, 'Android', 'Sdk', a)
		paths << os.join_path(home, 'env', 'Android', 'android-sdk-linux', a)
		paths << '/usr/local/lib/android/sdk'
	}
	return paths
}

// find returns the Android SDK of the host.
pub fn find(a mem.Allocator) SDK {
	alloc :: __pick_allocator(a, context.@allocator)
	for name in ['ANDROID_SDK_ROOT', 'ANDROID_HOME'] {
		root := build.env_path(name, alloc)
		if root != '' {
			if os.is_dir(root, alloc) {
				return SDK{
					allocator: alloc
					root:      root.trim_right('/\\', alloc)
					source:    'env ${name}'@(alloc)
				}
			}
			$if @d.debug_sdk {
				eprintln('SDK found via ${name} "${root}" is not a directory.')
			}
		}
	}
	for dir in possible_sdk_paths(alloc) {
		if os.is_dir(dir, alloc) {
			return SDK{
				allocator: alloc
				root:      dir
				source:    'default path'
			}
		}
	}
	// Try and detect by getting path to 'adb'
	adb_path := os.find_abs_path_of_executable('adb${build.dot_exe}', alloc) or { '' }
	if adb_path != '' {
		// adb normally reside in 'path/to/sdk_root/platform-tools/'
		root := os.real_path(os.join_path(os.dir(os.real_path(adb_path, alloc), alloc), '..', alloc), alloc)
		if os.is_dir(os.join_path_single(root, 'platform-tools', alloc), alloc) {
			return SDK{
				allocator: alloc
				root:      root
				source:    'found via `adb` in PATH'
			}
		}
	}
	// Check the `sdkmanager` bootstrapped by `wlang android install`
	cached := cache_dir(alloc)
	if os.is_executable(os.join_path(cached, 'cmdline-tools', 'tools', 'bin', 'sdkmanager${build.dot_bat}', alloc), alloc) {
		return SDK{
			allocator: alloc
			root:      cached
			source:    'W cache'
		}
	}
	// Try and detect by getting path to 'sdkmanager'
	sdkm_path := os.find_abs_path_of_executable('sdkmanager${build.dot_bat}', alloc) or { '' }
	if sdkm_path != '' {
		// sdkmanager used to reside in 'path/to/sdk_root/cmdline-tools/tools/bin'
		// but in older setups it could reside in 'path/to/sdk_root/tools/bin'
		// and newer setups in 'path/to/sdk_root/cmdline-tools/latest/bin' or
		// supposedly 'path/to/sdk_root/cmdline-tools/<version>/bin'
		// ... Android development is a complete mess. *sigh* ...
		// For help and updates, please see
		// https://stackoverflow.com/a/61176718
		bin := os.dir(os.real_path(sdkm_path, alloc), alloc)
		root := if bin.contains('cmdline-tools') {
			os.real_path(os.join_path(bin, '..', '..', '..', alloc), alloc)
		} else {
			os.real_path(os.join_path(bin, '..', '..', alloc), alloc)
		}
		if os.is_dir(root, alloc) {
			return SDK{
				allocator: alloc
				root:      root
				source:    'found via `sdkmanager` in PATH'
			}
		}
	}
	return SDK{
		allocator: alloc
	}
}

// cache_dir returns the directory W bootstraps SDK tools into.
pub fn cache_dir(a mem.Allocator) string {
	return os.join_path(build.cache_dir(a), 'android', 'sdk', a)
}

// is_found returns `true` if the SDK is found.
pub fn (s &SDK) is_found() bool {
	return s.root != ''
}

// path returns `parts` joined to the SDK root, or an empty string if no SDK is found.
fn (s &SDK) path(parts ...string, a mem.Allocator) string {
	if s.root == '' {
		return ''
	}
	p := s.root
	for part in parts {
		p = os.join_path_single(p, part, a)
	}
	return p
}

// build_tools_root returns the `build-tools` directory of the SDK.
pub fn (s &SDK) build_tools_root() string {
	return s.path('build-tools', s.allocator)
}

// platform_tools_root returns the `platform-tools` directory of the SDK.
pub fn (s &SDK) platform_tools_root() string {
	return s.path('platform-tools', s.allocator)
}

// platforms_root returns the `platforms` directory of the SDK.
pub fn (s &SDK) platforms_root() string {
	return s.path('platforms', s.allocator)
}

// apis_available returns the API levels of the installed `platforms;android-<N>`, highest first.
// Currently we don't support non-standard API levels like "android-S" (Android 12 developer preview).
pub fn (s &SDK) apis_available() []int {
	a := s.allocator
	apis := []int{@allocator: a}
	for name in build.ls_dirs_version_sorted(s.platforms_root(), a) {
		if !name.starts_with('android-') {
			continue
		}
		level := name.all_after('android-', a)
		if level.is_int() {
			apis << level.int()
		}
	}
	// highest first
	for i := 1; i < apis.len; i++ {
		for j := i; j > 0 && apis[j - 1] < apis[j]; j-- {
			tmp := apis[j - 1]
			apis[j - 1] = apis[j]
			apis[j] = tmp
		}
	}
	return apis
}

// has_api returns `true` if the platform of API level `api` is installed.
pub fn (s &SDK) has_api(api int) bool {
	return api in s.apis_available()
}

// default_api_level returns the highest installed API level, or 0.
pub fn (s &SDK) default_api_level() int {
	apis := s.apis_available()
	return if apis.len > 0 { apis[0] } else { 0 }
}

// android_jar returns the path to `android.jar` of API level `api`.
pub fn (s &SDK) android_jar(api int) string {
	return s.path('platforms', 'android-${api}'@(s.allocator), 'android.jar', s.allocator)
}

// build_tools_available returns the installed build-tools versions, highest first.
// NOTE: don't filter out exotic entries like "debian", instead place them last.
pub fn (s &SDK) build_tools_available() []string {
	return build.ls_dirs_version_sorted(s.build_tools_root(), s.allocator)
}

// has_build_tools returns `true` if build-tools `version` is installed.
pub fn (s &SDK) has_build_tools(version string) bool {
	return version in s.build_tools_available()
}

// default_build_tools_version returns the highest installed build-tools version, or an empty string.
pub fn (s &SDK) default_build_tools_version() string {
	available := s.build_tools_available()
	return if available.len > 0 { available[0] } else { '' }
}

// build_tool returns the path of `name` in build-tools `version` (`.bat` added on Windows if `is_script`).
pub fn (s &SDK) build_tool(version string, name string, is_script bool) string {
	a := s.allocator
	ext := if is_script { build.dot_bat } else { build.dot_exe }
	return s.path('build-tools', version, '${name}${ext}'@(a), a)
}
