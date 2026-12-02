// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.build
$import w.build.android
$import ffi.platforms.android as ffi_android_plugin
$import sdl.platforms.android as sdl_android_plugin

// list returns the targets of app builds `cmd/wbuild` has, with the plugins shipped with W compiled in.
pub fn list(a mem.Allocator) []build.Target {
	out := []build.Target{@allocator: a}
	out << android.target([
		android.compiled_in('sdl/platforms/android/android.w', sdl_android_plugin.plugin(), a),
		android.compiled_in('ffi/platforms/android/android.w', ffi_android_plugin.plugin(), a),
	])
	out << build.Target{
		name:         'ios'
		package_exts: ['ipa', 'app']
		apps_only:    true
		unsupported:  'iOS apps are not supported yet, see `docs/DOCS.md`'
	}
	return out
}

// names returns the names of the targets of `list`.
pub fn names(a mem.Allocator) []string {
	out := []string{@allocator: a}
	for t in list(a) {
		out << t.name
	}
	return out
}
