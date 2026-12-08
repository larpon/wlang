// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import term.message
$import w.build
$import w.bytecode.vm
$import w.bytecode.vm.host as vm_host
$import w.build.android.env
$import w.doctor

// ActivePlugin is a plugin taking part in a build.
pub struct ActivePlugin {
	name    string
	path    string // the plugin file
	plugin  Plugin
	source  string // `compiled in` or `vm`
	program &vm_host.Program = nil // the VM running the plugin, `nil` if it is compiled in
	hooks   VMHooks // handles of the hooks of `plugin` if it runs on the VM
	args    []build.KeyValue
}

// VMHooks are the handles of the hooks of a plugin running on the VM, a `nil` hook has none.
pub struct VMHooks {
	describe vm.HostHandle
	doctor   vm.HostHandle
	resolve  vm.HostHandle
	native   vm.HostHandle
	package  vm.HostHandle
	command  vm.HostHandle
}

// Plugins are the active plugins of a build and what they changed.
pub struct Plugins {
	active     []ActivePlugin
	modules    []string // files of the modules the program imports
	java_min_8 bool
	allocator  mem.Allocator
}

// load_plugins returns the plugins of `opt.common.plugins` and of the module files `modules`.
pub fn load_plugins(inv &build.Invocation, opt &Options, modules []string) !Plugins {
	a := inv.allocator
	ps := Plugins{
		active:    []ActivePlugin{@allocator: a}
		modules:   []string{@allocator: a}
		allocator: a
	}
	for spec in opt.common.plugins {
		ps.activate(inv, opt, build.plugin_file(spec, target_name, inv.w_root, a)!)!
	}
	ps.add_imported(inv, opt, modules)!
	return ps
}

// add_imported activates the plugins of the imported modules `modules` and returns `true` if one was added.
pub fn (ps &Plugins) add_imported(inv &build.Invocation, opt &Options, modules []string) !bool {
	added := false
	for m in modules {
		if m !in ps.modules {
			ps.modules << m
		}
		path := build.module_plugin_file(m, target_name, inv.allocator)
		if path != '' && ps.activate(inv, opt, path)! {
			added = true
		}
	}
	return added
}

// activate makes the plugin `path` active and returns `true`, `false` if it already is.
fn (ps &Plugins) activate(inv &build.Invocation, opt &Options, path string) !bool {
	a := inv.allocator
	name := build.plugin_name_of(path, target_name, a)
	// a plugin of `opt.common.plugins` replaces the module plugin of the same name
	for p in ps.active {
		if p.path == path || p.name == name {
			return false
		}
	}
	if !build.is_trusted_plugin(name, path, inv.w_root, opt.common.allowed_plugins, a) {
		return error('plugin "${name}" ("${path}") is not trusted. Plugins run code while building, trust it with `${inv.exe_name} android plugin trust ${path}` or for one run with `-allow-plugin ${name}`'@error)
	}
	ap := ActivePlugin{
		name: name
		path: path
		args: build.plugin_args(opt.common.plugin_args, name, a)
	}
	if shipped := build.compiled_in_plugin(inv.plugins, path, inv.w_root, a) {
		if shipped.type != $typeof(Plugin) {
			panic('(${@code.file}:${@code.line}) the compiled in plugin "${path}" is not an Android plugin')
		}
		ap.plugin = $to.<Plugin>(shipped.data)
		ap.source = 'compiled in'
	} else {
		ap.program = build.load_vm_plugin(path, inv.wlang, a)!
		caller := ap.program.caller
		plugin_fn := caller.make_call_handle('plugin') or {
			return error('plugin "${path}" has no `pub fn plugin() Plugin`'@error)
		}
		ap.plugin = caller.call.<Plugin>(plugin_fn) or {
			return error('plugin "${path}": `pub fn plugin() Plugin` failed: ${err.msg()}'@error)
		}
		caller.release_handle(plugin_fn)
		ap.hooks = make_vm_hooks(caller, &ap.plugin) or { return error('plugin "${path}": ${err.msg()}'@error) }
		ap.source = 'vm'
	}
	if ap.plugin.name != '' {
		ap.name = ap.plugin.name
	}
	message.eprintln(.notice, 'plugin ${ap.name} ${ap.plugin.version} (${path}, ${ap.source}) active'@(a))
	ps.active << ap
	if ap.plugin.describe != nil {
		req := ps.make_request(inv, opt, &ap)
		describe := ap.call_describe(&req) or { return error('plugin "${ap.name}": describe failed: ${err.msg()}'@error) }
		apply_describe(opt, &describe)
	}
	return true
}

// make_vm_hooks returns the handles of the hooks of `plugin`, a plugin running on the VM of `caller`.
fn make_vm_hooks(caller &vm.HostCaller, plugin &Plugin) !VMHooks {
	hooks := VMHooks{}
	if plugin.describe != nil {
		hooks.describe = caller.make_fn_handle(plugin.describe)!
	}
	if plugin.doctor != nil {
		hooks.doctor = caller.make_fn_handle(plugin.doctor)!
	}
	if plugin.resolve != nil {
		hooks.resolve = caller.make_fn_handle(plugin.resolve)!
	}
	if plugin.native != nil {
		hooks.native = caller.make_fn_handle(plugin.native)!
	}
	if plugin.package != nil {
		hooks.package = caller.make_fn_handle(plugin.package)!
	}
	if plugin.command != nil {
		hooks.command = caller.make_fn_handle(plugin.command)!
	}
	return hooks
}

// make_request returns the `Request` for plugin `p`.
fn (ps &Plugins) make_request(inv &build.Invocation, opt &Options, p &ActivePlugin) Request {
	a := inv.allocator
	host := env.detect(a)
	return Request{
		target:        'android'
		plugin_dir:    os.dir(p.path, a)
		args:          p.args
		app_name:      opt.common.app_name
		package_id:    opt.common.app_id
		activity_name: opt.activity_name
		lib_name:      opt.lib_name
		is_prod:       opt.common.is_prod
		verbosity:     opt.common.verbosity
		min_sdk:       opt.min_sdk
		api_level:     opt.api_level
		archs:         opt.common.archs
		ndk_version:   opt.ndk_version
		ndk_root:      host.ndk.version_root(opt.ndk_version)
		sdk_root:      host.sdk.root
		jdk_root:      host.jdk.root
		build_tools:   opt.build_tools
		work_dir:      os.join_path(opt.common.work_dir, 'plugins', p.name, a)
		cache_dir:     os.join_path(build.cache_dir(a), 'android', 'plugins', p.name, a)
		modules:       ps.modules
	}
}

// call_describe calls the `describe` hook of `p`, compiled in or on the VM.
fn (p &ActivePlugin) call_describe(req &Request) !Describe {
	if p.program == nil {
		return p.plugin.describe(req)
	}
	return p.program.caller.call.<Describe>(p.hooks.describe, vm.host_arg(req))
}

// call_doctor calls the `doctor` hook of `p`, compiled in or on the VM.
fn (p &ActivePlugin) call_doctor(req &Request) !doctor.Section {
	if p.program == nil {
		return p.plugin.doctor(req)
	}
	return p.program.caller.call.<doctor.Section>(p.hooks.doctor, vm.host_arg(req))
}

// call_resolve calls the `resolve` hook of `p`, compiled in or on the VM.
fn (p &ActivePlugin) call_resolve(req &Request) !Resolve {
	if p.program == nil {
		return p.plugin.resolve(req)
	}
	return p.program.caller.call.<Resolve>(p.hooks.resolve, vm.host_arg(req))
}

// call_native calls the `native` hook of `p`, compiled in or on the VM.
fn (p &ActivePlugin) call_native(req &NativeRequest) !build.Native {
	if p.program == nil {
		return p.plugin.native(req)
	}
	return p.program.caller.call.<build.Native>(p.hooks.native, vm.host_arg(req))
}

// call_package calls the `package` hook of `p`, compiled in or on the VM.
fn (p &ActivePlugin) call_package(req &Request) !Package {
	if p.program == nil {
		return p.plugin.package(req)
	}
	return p.program.caller.call.<Package>(p.hooks.package, vm.host_arg(req))
}

// call_command calls the `command` hook of `p`, compiled in or on the VM.
fn (p &ActivePlugin) call_command(req &CommandRequest) !int {
	if p.program == nil {
		return p.plugin.command(req)
	}
	return p.program.caller.call.<int>(p.hooks.command, vm.host_arg(req))
}

// apply_describe applies the defaults a plugin describes to options the user did not set.
fn apply_describe(opt &Options, describe &Describe) {
	if describe.lib_name != '' {
		opt.lib_name = describe.lib_name
		opt.fixed_lib_name = true
	}
	if describe.package_id != '' && (opt.common.app_id == '' || opt.common.app_id == opt.default_package_id) {
		// a plugin found by import is activated after the options are resolved
		if opt.common.app_id != '' {
			opt.common.app_id = describe.package_id
		}
		opt.default_package_id = describe.package_id
	}
	if describe.activity_name != '' && (opt.activity_name == '' || opt.activity_name == opt.default_activity_name) {
		opt.activity_name = describe.activity_name
		opt.default_activity_name = describe.activity_name
	}
	if describe.icon_mipmaps {
		opt.icon_mipmaps = true
	}
	for t in describe.log_tags {
		if t !in opt.log_tags {
			opt.log_tags << t
		}
	}
}

// resolve calls the `resolve` hooks and applies their requirements to `opt`.
pub fn (ps &Plugins) resolve(inv &build.Invocation, opt &Options) ! {
	a := inv.allocator
	for p in ps.active {
		if p.plugin.resolve == nil {
			continue
		}
		req := ps.make_request(inv, opt, &p)
		r := p.call_resolve(&req) or {
			return error('plugin "${p.name}": ${err.msg()}'@error)
		}
		if r.min_sdk > opt.min_sdk {
			message.println(.notice, 'Raising the minimum SDK version to ${r.min_sdk} for plugin "${p.name}"'@(a))
			opt.min_sdk = r.min_sdk
		}
		if r.java_min_8 {
			ps.java_min_8 = true
		}
		host := env.detect(a)
		for c in r.components {
			name := c.all_before(';', a)
			version := c.all_after(';', a)
			if name == 'ndk' && !host.ndk.has_version(version) {
				message.eprintln(.warning, 'plugin "${p.name}" needs NDK ${version}'@(a), details: 'Install it with `${inv.exe_name} android install "${c}"` and build with `-ndk ${version}`'@(a))
			}
		}
	}
}

// native_extras returns what the plugins add to the native build of all archs of `opt`.
pub fn (ps &Plugins) native_extras(inv &build.Invocation, host &env.Env, opt &Options) !CompileExtras {
	a := inv.allocator
	extras := CompileExtras{
		cflags:  #[string][]string{@allocator: a}
		ldflags: #[string][]string{@allocator: a}
		libs:    #[string][]NativeLib{@allocator: a}
		entries: ['ANativeActivity_onCreate']
	}
	for p in ps.active {
		if p.plugin.native == nil {
			continue
		}
		for arch in opt.common.archs {
			req := NativeRequest{
				req:       ps.make_request(inv, opt, &p)
				arch:      arch
				w_arch:    abi_to_arch(arch)
				toolchain: host.ndk.toolchain(opt.ndk_version, arch, opt.min_sdk, a)!
				libs_dir:  host.ndk.libs_path(opt.ndk_version, arch, opt.min_sdk)!
			}
			n := p.call_native(&req) or {
				return error('plugin "${p.name}" (${arch}): ${err.msg()}'@error)
			}
			for f in n.cflags {
				extras.cflags[arch] << f
			}
			for f in n.ldflags {
				extras.ldflags[arch] << f
			}
			for f in n.objects {
				extras.libs[arch] << NativeLib{
					path: f
				}
			}
			for f in n.shared_libs {
				extras.libs[arch] << NativeLib{
					path:      f
					is_shared: true
				}
			}
			for s in n.entries {
				if s !in extras.entries {
					extras.entries << s
				}
			}
		}
	}
	return extras
}

// package_extras returns what the plugins add to the package.
pub fn (ps &Plugins) package_extras(inv &build.Invocation, opt &Options) !PackageExtras {
	a := inv.allocator
	extras := PackageExtras{
		java_dirs:      []string{@allocator: a}
		res_dirs:       []string{@allocator: a}
		assets:         []string{@allocator: a}
		permissions:    []string{@allocator: a}
		features:       []string{@allocator: a}
		manifest_attrs: #[string]string{@allocator: a}
		activity_attrs: #[string]string{@allocator: a}
		activity_xml:   []string{@allocator: a}
		patches:        []Patch{@allocator: a}
		gles_version:   gles_version_of(opt)
		vulkan:         uses_vulkan(opt)
	}
	for p in ps.active {
		if p.plugin.package == nil {
			continue
		}
		req := ps.make_request(inv, opt, &p)
		pk := p.call_package(&req) or {
			return error('plugin "${p.name}": ${err.msg()}'@error)
		}
		for dir in pk.java_dirs {
			extras.java_dirs << dir
		}
		for dir in pk.res_dirs {
			extras.res_dirs << dir
		}
		for asset in pk.assets {
			extras.assets << asset
		}
		for permission in pk.permissions {
			extras.permissions << permission
		}
		for feature in pk.features {
			extras.features << feature
		}
		if pk.activity_class != '' {
			extras.activity_class = pk.activity_class
		}
		for kv in pk.manifest_attrs {
			extras.manifest_attrs[kv.key] = kv.value
		}
		for kv in pk.activity_attrs {
			extras.activity_attrs[kv.key] = kv.value
		}
		for x in pk.activity_xml {
			extras.activity_xml << x
		}
		for pt in pk.patches {
			extras.patches << pt
		}
		if pk.gles_version > extras.gles_version {
			extras.gles_version = pk.gles_version
		}
		if pk.vulkan {
			extras.vulkan = true
		}
	}
	return extras
}

// doctor adds the sections of the plugins to `r`.
pub fn (ps &Plugins) doctor(inv &build.Invocation, opt &Options, r &doctor.Report) {
	a := inv.allocator
	r.section('Plugins')
	r.add('Installed', '${build.installed_plugins(a).len}'@(a), doctor.Item{
		source: build.plugins_dir(a)
	})
	for p in ps.active {
		r.add(p.name, '${p.plugin.version} ${p.source}'@(a), doctor.Item{
			source: p.path
		})
	}
	for p in ps.active {
		if p.plugin.doctor == nil {
			continue
		}
		req := ps.make_request(inv, opt, &p)
		s := p.call_doctor(&req) or {
			r.add(p.name, 'doctor failed: ${err.msg()}'@(a), doctor.Item{
				status: .warning
			})
			continue
		}
		r.sections << s
	}
}

// command runs the command of the plugin `name` with `args`.
pub fn (ps &Plugins) command(inv &build.Invocation, opt &Options, name string, args []string) !bool {
	for p in ps.active {
		if p.name != name || p.plugin.command == nil {
			continue
		}
		req := CommandRequest{
			req:  ps.make_request(inv, opt, &p)
			args: args
		}
		p.call_command(&req)!
		return true
	}
	return false
}

// gles_version_of returns the GLES version the program uses: 3 if it imports `gfx` without another backend.
fn gles_version_of(opt &Options) int {
	for define in opt.common.defines {
		if define.starts_with('gfx_backend=') && define != 'gfx_backend=gl' {
			return 0
		}
	}
	return if opt.uses_gfx { 3 } else { 0 }
}

fn uses_vulkan(opt &Options) bool {
	return 'gfx_backend=vulkan' in opt.common.defines
}
