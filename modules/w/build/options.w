// Copyright(C) 2019-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w.cc
$import w.cli

// Options are common options of all app builds for all targets. Most fields map 1:1 to a flag of `flags_list`.
// See  also: `Options.set`
pub struct Options {
	verbosity       int
	work_dir        string // temporary work directory
	parallel        bool = true // run, what can be run, in parallel
	cache           bool = true // use the build caches
	run             bool // run app after building it (`wlang -os <target> run`)
	input           string // `.w` files, directory with `.w` files or package
	output          string // path to write the final output (dir/file)
	app_name        string
	app_id          string // reverse domain id of the app (e.g. "org.company.app")
	version         string // version shown to users (e.g. "1.2.0")
	icon            string // app icon (png)
	assets          []string // asset dir(s) or file(s) to include in the package
	archs           []string // compile for these archs of the target, all supported archs if empty
	is_prod         bool // `-prod`
	flags           cc.Flags // `-cflags` and `-ldflags` of all archs
	arch_flags      #[string]cc.Flags // `-cflags-<arch>`, by W arch
	defines         []string // `-d` defines of the W program
	plugins         []string // plugins to activate *besides* those found via imports
	plugin_args     []string // `<plugin>:<key>=<value>` arguments of plugins
	allowed_plugins []string // plugins trusted for this run
	allocator       mem.Allocator
}

// flags_list returns the flags that all app build targets have. `wlang` adds them to its own flags.
pub fn flags_list(a mem.Allocator) []cli.Flag {
	out := []cli.Flag{@allocator: a}
	for f in common_flags {
		out << f
	}
	return out
}

common_flags :: [15]cli.Flag{
	cli.Flag{name: 'verbosity', kind: .value, help: 'verbosity level (1-3) of builds'},
	cli.Flag{name: 'nocache', kind: .toggle, help: 'do not use build caches'},
	cli.Flag{name: 'app-name', kind: .value, help: 'pretty app name'},
	cli.Flag{name: 'app-id', kind: .value, help: 'app id (e.g. "org.company.app")'},
	cli.Flag{name: 'app-version', kind: .value, help: 'app version (e.g. "1.2.0")'},
	cli.Flag{name: 'icon', kind: .value, help: 'app icon (png)', complete: '*.png'},
	cli.Flag{name: 'assets', kind: .list, help: 'asset dir(s) to include in build', complete: 'dirs'},
	cli.Flag{name: 'plugin', kind: .list, help: 'force activate a plugin (name or path)'},
	cli.Flag{name: 'allow-plugin', kind: .list, help: 'trust a plugin for this run'},
	cli.Flag{name: 'plugin-arg', kind: .list, help: 'argument of a plugin, `<plugin>:<key>=<value>`'},
	cli.Flag{name: 'no-dot-w', kind: .toggle, help: 'do not read `.w` files'},
	cli.Flag{name: 'cflags-arm64', kind: .list, help: 'C compiler flags for the `arm64` arch only'},
	cli.Flag{name: 'cflags-arm32', kind: .list, help: 'C compiler flags for the `arm32` arch only'},
	cli.Flag{name: 'cflags-i386', kind: .list, help: 'C compiler flags for the `i386` arch only'},
	cli.Flag{name: 'cflags-amd64', kind: .list, help: 'C compiler flags for the `amd64` arch only'},
} // flags of all app build targets

// is_flag returns `true` if `name` is a flag of `flags_list`, or a per arch C flag.
pub fn is_flag(name string) bool {
	if name.starts_with('cflags-') {
		return true
	}
	for f in common_flags {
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
		// one work dir per process so builds running at the same time does not remove eachother's files
		work_dir:        os.join_path(os.w_tmp_dir(alloc), 'app', os.getpid().str(), alloc)
		assets:          []string{@allocator: alloc}
		archs:           []string{@allocator: alloc}
		flags:           cc.make_flags(alloc)
		arch_flags:      #[string]cc.Flags{@allocator: alloc}
		defines:         []string{@allocator: alloc}
		plugins:         []string{@allocator: alloc}
		plugin_args:     []string{@allocator: alloc}
		allowed_plugins: []string{@allocator: alloc}
		allocator:       alloc
	}
}

// set sets the option of the flag `name` to `value` and returns `true`, or `false`.
pub fn (o &Options) set(name string, value string) !bool {
	a := o.allocator
	match name {
		'verbosity' {
			if !value.is_int() {
				return error('flag `-verbosity` needs a number (1-3), not `${value}`'@error)
			}
			o.verbosity = value.int()
		}
		'nocache' {
			o.cache = false
		}
		'app-name' {
			o.app_name = value.clone(a)
		}
		'app-id' {
			o.app_id = value.clone(a)
		}
		'app-version' {
			o.version = value.clone(a)
		}
		'icon' {
			o.icon = value.clone(a)
		}
		'assets' {
			append_once(&o.assets, value, a)
		}
		'plugin' {
			append_once(&o.plugins, value, a)
		}
		'allow-plugin' {
			append_once(&o.allowed_plugins, value, a)
		}
		'plugin-arg' {
			if !value.contains(':') || !value.contains('=') {
				return error('flag `-plugin-arg` needs `<plugin>:<key>=<value>`, not `${value}`'@error)
			}
			append_once(&o.plugin_args, value, a)
		}
		'no-dot-w' {}
		else {
			if name.starts_with('cflags-') {
				arch := name.all_after('cflags-', a)
				flags := o.arch_flags[arch] or { cc.make_flags(a) }
				flags.add_text(value, .compile, a)
				o.arch_flags[arch] = flags
				return true
			}
			return false
		}
	}
	return true
}

// flags_of returns the C flags for W `arch`
pub fn (o &Options) flags_of(arch string) cc.Flags {
	out := cc.make_flags(o.allocator)
	if flags := o.arch_flags[arch] {
		out.merge(&flags)
	}
	out.merge(&o.flags)
	return out
}

// verbose prints `msg` to STDOUT if `Options.verbosity` level is >= `verbosity_level`.
pub fn (o &Options) verbose(verbosity_level int, msg string) {
	if o.verbosity >= verbosity_level {
		println(msg)
	}
}

// append_once appends a copy of `value` to `list` if it is not already in it.
pub fn append_once(list &[]string, value string, a mem.Allocator) {
	if value !in list {
		list << value.clone(a)
	}
}

// file_ext returns extension of `path` without the dot, or an empty string.
pub fn file_ext(path string, a mem.Allocator) string {
	name := os.file_name(path, a)
	idx := name.last_index('.') or { return '' }
	if idx <= 0 {
		return ''
	}
	return name.substr(idx + 1, int(name.len), a)
}

// file_name_of returns `app_name` as a file name: lower case, spaces as `_` and no path separators.
pub fn file_name_of(app_name string, a mem.Allocator) string {
	return app_name.replace(os.c_path_separator, '', a).replace(' ', '_', a).to_lower(a)
}

// lib_name_of returns native library name of the app named `app_name`.
pub fn lib_name_of(app_name string, a mem.Allocator) string {
	return app_name.replace(' ', '_', a).to_lower(a)
}
