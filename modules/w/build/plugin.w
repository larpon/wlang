// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

$import mem
$import os
$import w.cc

// NOTE: a target has its own plugin API, a plugin of a module is `<module dir>/platforms/<target>/<target>.w`.
// The native code of all targets is `NativeRequest` and `Native`.
// CompiledInPlugin is a plugin shipped with W, compiled into `wlang` (`w.build.targets` lists them) so it runs as native
// code. Other plugins run on the VM of `wlang`.

pub struct CompiledInPlugin {
	path   string // plugin file, relative to `<w_root>/modules` with `/` separators
	plugin any // plugin value of the plugin API of the target
}

pub fn compiled_in_plugin(plugins []CompiledInPlugin, path string, w_root string, a mem.Allocator) ?any {
	if w_root == '' {
		return none
	}
	modules := os.real_path(os.join_path_single(w_root, 'modules', a), a)
	if !path.starts_with('${modules}${os.c_path_separator}'@(a)) {
		return none
	}
	rel := path.substr(int(modules.len) + 1, int(path.len), a).replace('\\', '/', a)
	for p in plugins {
		if p.path == rel {
			return p.plugin
		}
	}
	return none
}

pub struct KeyValue {
	key   string
	value string
}

pub struct NativeRequest {
	target     string
	plugin_dir string // directory of the plugin file
	args       []KeyValue // `-plugin-arg <plugin>:<key>=<value>` values for this plugin
	is_prod    bool
	verbosity  int
	arch       string
	w_arch     string
	toolchain  cc.Toolchain
	work_dir   string
	cache_dir  string
	modules    []string
}

// arg returns value of the plugin argument `key`, or `default_value`.
pub fn (r &NativeRequest) arg(key string, default_value string) string {
	for kv in r.args {
		if kv.key == key {
			return kv.value
		}
	}
	return default_value
}

// Native is code a plugin adds for one arch.
pub struct Native {
	cflags      []string // C flags (e.g. `-I` of the library headers)
	ldflags     []string // linker flags
	objects     []string // `.o` and `.a` files linked
	shared_libs []string // `.so` files linked and/or packaged next to program
	entries     []string // kept linker symbols (`-u`)
}

// add adds the native code of `n` to `out`.
pub fn (out &Native) add(n &Native) {
	for f in n.cflags {
		out.cflags << f
	}
	for f in n.ldflags {
		out.ldflags << f
	}
	for f in n.objects {
		out.objects << f
	}
	for f in n.shared_libs {
		out.shared_libs << f
	}
	for s in n.entries {
		if s !in out.entries {
			out.entries << s
		}
	}
}
