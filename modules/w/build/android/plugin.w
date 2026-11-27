// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import w.build
$import w.cc
$import w.doctor

// Plugin is an app builder plugin: hooks the builder calls at defined points, they return typed contributions.
// A plugin of a module is `<module dir>/platforms/<target>/<target>.w` with `pub fn plugin() Plugin`, active if
// the program imports the module. Plugins shipped with W are compiled into `cmd/wbuild`, others run on the VM.
// All hooks are optional.
// TODO: the request and reply types did not support maps values are copied in and out of the VM - this is fixed now!
pub struct Plugin {
	name     string
	version  string
	describe fn (req &Request) !Describe = nil // flags, defaults and log tags
	doctor   fn (req &Request) !doctor.Section = nil // a section of `doctor`
	resolve  fn (req &Request) !Resolve = nil // requirements, called after the options are resolved
	native   fn (req &NativeRequest) !build.Native = nil // builds third party code for one arch
	package  fn (req &Request) !Package = nil // Java sources, resources, assets, manifest parts
	command  fn (req &CommandRequest) !int = nil // `wlang <target> <plugin name> [args]`, returns the exit code
}

pub struct Request {
	target        string // `android`
	plugin_dir    string // directory of the plugin file
	args          []build.KeyValue // `-plugin-arg <plugin>:<key>=<value>` values for this plugin
	app_name      string
	package_id    string
	activity_name string
	lib_name      string
	is_prod       bool
	verbosity     int
	min_sdk       int
	api_level     int
	archs         []string // Android ABI names
	ndk_version   string
	ndk_root      string // root of the NDK version used
	sdk_root      string
	jdk_root      string
	build_tools   string
	work_dir      string // a directory of the plugin in the build work dir
	cache_dir     string // a directory of the plugin in the W cache, it survives builds
	modules       []string // files of the modules the program imports
}

// arg returns the value of the plugin argument `key`, or `default_value`.
pub fn (r &Request) arg(key string, default_value string) string {
	for kv in r.args {
		if kv.key == key {
			return kv.value
		}
	}
	return default_value
}

// NativeRequest is `Request` for one arch, with the C toolchain of the NDK.
pub struct NativeRequest {
	req       Request
	arch      string // Android ABI name, e.g. `arm64-v8a`
	w_arch    string // W arch name, e.g. `arm64`
	toolchain cc.Toolchain // NDK `clang`, `clang++` and `llvm-ar` with `--target=<triple><min_sdk>` in `flags`
	libs_dir  string // NDK system libraries of `arch` at `min_sdk`
}

// Describe is what a plugin is and changes about the defaults.
pub struct Describe {
	lib_name      string // the native library name the plugin's Java code loads (e.g. `main`)
	package_id    string // default package id
	activity_name string // default activity (a fully qualified class name)
	icon_mipmaps  bool
	log_tags      []string
}

// Resolve is what a plugin needs.
pub struct Resolve {
	min_sdk    int // raises the minimum SDK version if higher
	java_min_8 bool // the plugin's Java needs source level 8 (lambdas)
	components []string // SDK components it needs (`ndk;25.1.8937393`), checked and reported
}

// Package is what a plugin adds to the package.
pub struct Package {
	java_dirs      []string
	res_dirs       []string
	assets         []string
	permissions    []string
	features       []string // `<name>` or `<name>:required`
	activity_class string // fully qualified main activity class
	manifest_attrs []build.KeyValue // attributes of `application`
	activity_attrs []build.KeyValue // attributes of `activity`
	activity_xml   []string // XML elements added inside `activity`
	gles_version   int
	vulkan         bool
	patches        []Patch
}

// Patch replaces `old` with `new` in the file `file` (relative to the package base) of the prepared package.
// It fails loudly if `old` is not found exactly once.
pub struct Patch {
	file string
	old  string
	new  string
}

// CommandRequest is a plugin command, `wlang <target> <plugin name> [args]`.
pub struct CommandRequest {
	req  Request
	args []string
}

// compiled_in returns `plugin` of the plugin file `path` (relative to `<w_root>/modules`) as a plugin compiled into
// `wlang`.
pub fn compiled_in(path string, plugin Plugin, a mem.Allocator) build.CompiledInPlugin {
	return build.CompiledInPlugin{
		path:   path
		plugin: any{
			type: $typeof(Plugin)
			data: mem.clone(plugin, a)
		}
	}
}
