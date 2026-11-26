// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.build
$import w.dotw

// target returns the Android target of app builds with the compiled in `plugins`.
pub fn target(plugins []build.CompiledInPlugin) build.Target {
	return build.Target{
		name:         target_name
		package_exts: ['apk', 'aab']
		apps_only:    true
		flags:        flags_list
		prepare:      prepare_artifact
		native:       arch_builds
		package:      package_artifact
		run:          run_artifact
		explain:      explain_error
		command:      platform_command
		usage:        platform_usage
		completion:   platform_completion
		dot_w_flags:  dot_w_flags
		cache_dirs:   ['android/obj', 'android/out', 'android/dex', 'android/plugins']
		plugins:      plugins
	}
}

// dot_w_flags returns the flags of field `android` of the `DotW{...}` value of `.w` file `f`, with `prod` the ones of
// `prod_keystore` last.
pub fn dot_w_flags(f &dotw.DotWFile, prod bool, a mem.Allocator) []string {
	o := f.dot_w.android
	out := []string{@allocator: a}
	build.add_flag(&out, 'app-name', o.app_name, a)
	build.add_flag(&out, 'package-id', o.package_id, a)
	build.add_flag(&out, 'activity-name', o.activity_name, a)
	add_number_flag(&out, 'version-code', o.version_code, a)
	build.add_flag(&out, 'version-name', o.version_name, a)
	add_number_flag(&out, 'min-sdk', o.min_sdk, a)
	add_number_flag(&out, 'api', o.api, a)
	build.add_flag(&out, 'build-tools', o.build_tools, a)
	build.add_flag(&out, 'ndk', o.ndk, a)
	build.add_flag(&out, 'arch', o.archs.join(',', a), a)
	build.add_flag(&out, 'package', o.package, a)
	build.add_flag(&out, 'icon', f.resolve(o.icon, a), a)
	if o.icon_mipmaps {
		out << '-icon-mipmaps'@(a)
	}
	for asset in o.assets {
		build.add_flag(&out, 'assets', f.resolve(asset, a), a)
	}
	for lib in o.libs {
		build.add_flag(&out, 'libs', f.resolve(lib, a), a)
	}
	build.add_flag(&out, 'platform-dir', f.resolve(o.platform_dir, a), a)
	add_keystore_flags(&out, f, o.keystore, a)
	for plugin in o.plugins {
		build.add_flag(&out, 'plugin', plugin, a)
	}
	for tag in o.log_tags {
		build.add_flag(&out, 'log-tag', tag, a)
	}
	for permission in o.permissions {
		build.add_flag(&out, 'permission', permission, a)
	}
	for feature in o.features {
		build.add_flag(&out, 'feature', feature, a)
	}
	if prod {
		add_keystore_flags(&out, f, o.prod_keystore, a)
	}
	return out
}

// add_number_flag adds the flag `-<name> <n>` to `out` if `n` is not `0`.
fn add_number_flag(out &[]string, name string, n int, a mem.Allocator) {
	if n != 0 {
		build.add_flag(out, name, '${n}'@(a), a)
	}
}

fn add_keystore_flags(out &[]string, f &dotw.DotWFile, keystore dotw.Keystore, a mem.Allocator) {
	build.add_flag(out, 'keystore', f.resolve(keystore.path, a), a)
	build.add_flag(out, 'keystore-alias', keystore.alias, a)
}
