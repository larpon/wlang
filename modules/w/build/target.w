// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import complete
$import w.cc
$import w.cli
$import w.dotw

// Target represents an app build target (Used by `-os <name>` and `wlang <name> <sub command>`)
// NOTE: `w.build.targets` lists the targets `wlang` has
pub struct Target {
	name         string // `-os` name and/or sub command of `wlang`
	package_exts []string // extensions of packages built
	unsupported  string
	apps_only    bool
	flags        fn (a mem.Allocator) []cli.Flag = nil
	prepare      fn (inv &Invocation) !Artifact = nil
	native       fn (artifact &Artifact, t &Transpiled) ![]ArchBuild = nil
	package      fn (artifact &Artifact, t &Transpiled, outputs []string) !string = nil
	run          fn (artifact &Artifact, package string) ! = nil
	explain      fn (artifact &Artifact, msg string) = nil
	command      fn (inv &Invocation, sub_command string, args []string) ! = nil
	usage        fn (exe_name string, a mem.Allocator) string = nil
	completion   fn (a mem.Allocator) complete.Command = nil
	dot_w_flags  fn (f &dotw.DotWFile, prod bool, a mem.Allocator) []string = nil
	cache_dirs   []string
	// plugins      []CompiledInPlugin
}

pub struct Artifact {
	inv              &Invocation = nil
	opt              &Options = nil
	state            &void = nil
	target_os        string
	kind             cc.OutputKind
	output_name      string
	archs            []string
	w_archs          []string
	is_package_input bool
}

// build_artifact builds artifact.
pub fn build_artifact(inv &Invocation, t &Target) ! {
	a := inv.allocator
	artifact := t.prepare(inv)!
	prune_cache(t.cache_dirs, a)
	defer {
		os.rmdir_all(artifact.opt.work_dir, a) or {}
	}
	pkg := artifact.opt.input
	if !artifact.is_package_input {
		transpiled := transpile(artifact.opt,
			target_os: artifact.target_os
			archs:     artifact.archs
			w_archs:   artifact.w_archs
			is_shared: artifact.kind == .shared
		)!
		nb := NativeBuild{
			target_os: artifact.target_os
			kind:      artifact.kind
			archs:     t.native(&artifact, &transpiled)!
		}
		nb.output_name = artifact.output_name
		outputs := compile_native(artifact.opt, &transpiled, &nb) or {
			if t.explain != nil {
				t.explain(&artifact, err.msg())
			}
			return err
		}
		pkg = t.package(&artifact, &transpiled, outputs)!
		if artifact.opt.verbosity > 0 || !artifact.opt.run {
			println('Generated ${os.real_path(pkg, a)}')
		}
	}
	if artifact.opt.run {
		if t.run == nil {
			return error('`run` of `-os ${t.name}` apps is not supported'@error)
		}
		t.run(&artifact, pkg)!
	}
}

pub fn app_values(inv &Invocation, flags []cli.Flag) ![]cli.Value {
	a := inv.allocator
	out := []cli.Value{@allocator: a}
	for v in inv.app_values {
		out << v
	}

	extra := cli.parse(inv.extra_args, flags, program: inv.exe_name, allocator: a)!
	if extra.rest.len > 0 {
		return error('unexpected arguments `${extra.rest.join(' ', a)}` after the input `${inv.input}`'@error)
	}
	for v in extra.values {
		out << v
	}
	return out
}

pub struct Invocation {
	exe_name    string
	version     string
	wlang       string
	w_root      string
	args        []string
	app_values  []cli.Value
	is_run      bool
	input       string
	extra_args  []string // arguments after input parsed as "app flags"
	output      string
	prod        bool
	flags       cc.Flags
	defines     []string
	archs       []string
	cc          string
	no_parallel bool
	dot_w_file  string
	dot_w_args  []string
	// plugins     []CompiledInPlugin
	allocator   mem.Allocator
}

pub fn (t &Target) all_flags(a mem.Allocator) []cli.Flag {
	out := flags_list(a)
	if t.flags != nil {
		for f in t.flags(a) {
			out << f
		}
	}
	return out
}

pub fn (t &Target) has_flag(name string) bool {
	if t.flags == nil {
		return false
	}
	for f in t.flags(context.temp_allocator) {
		if f.name == name {
			return true
		}
	}
	return false
}

pub fn (t &Target) is_package(path string) bool {
	return file_ext(path, context.temp_allocator) in t.package_exts
}

pub fn app_flags(f &dotw.DotWFile, a mem.Allocator) []string {
	out := []string{@allocator: a}
	app := f.dot_w.app
	add_flag(&out, 'app-name', app.name, a)
	add_flag(&out, 'app-id', app.id, a)
	add_flag(&out, 'app-version', app.version, a)
	if app.icon != '' {
		add_flag(&out, 'icon', f.resolve(app.icon, a), a)
	}
	for asset in app.assets {
		add_flag(&out, 'assets', f.resolve(asset, a), a)
	}
	return out
}

pub fn add_flag(out &[]string, name string, value string, a mem.Allocator) {
	if value == '' {
		return
	}
	out << '-${name}'@(a)
	out << value.clone(a)
}

// TODO: make a method of []Target
pub fn target_of(targets []Target, name string) ?Target {
	for t in targets {
		if t.name == name {
			return t
		}
	}
	return none
}

pub fn set_options(inv &Invocation, opt &Options) {
	opt.is_prod = inv.prod
	opt.parallel = !inv.no_parallel
	opt.input = inv.input
	opt.output = inv.output
	opt.run = inv.is_run
	opt.flags.merge(&inv.flags)
	for define in inv.defines {
		opt.defines << define
	}
	for arch in inv.archs {
		opt.archs << arch
	}
}
