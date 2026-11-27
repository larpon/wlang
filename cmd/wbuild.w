// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// wbuild is `wlang`s app builder.

$import mem
$import os
$import term.message
$import w.wlang
$import w.cc
$import w.cli
$import w.dotw
$import w.exe
$import w.build
$import w.build.targets
$import complete

version_info :: $run wlang.version_string()
exit_code_cli_usage_error :: 64 // "Command-line usage error"

struct Options {
	help        bool
	version     bool
	interpret   bool
	output      string
	define      []string
	cc          string
	flags       cc.Flags // `-cflags` and `-ldflags`
	os          string
	arch        string
	prod        bool
	no_parallel bool
	no_dot_w    bool // do not read `.w` files
	paths       []string // input and program arguments (sin sub command)
	app_values  []cli.Value // app builder flags (see `w.build.flags_list`)
}

fn (o &Options) set(name string, value string, al mem.Allocator) {
	match name {
		'help' {
			o.help = true
		}
		'version' {
			o.version = true
		}
		'interpret' {
			o.interpret = true
		}
		'output' {
			o.output = value
		}
		'define' {
			o.define << value
		}
		'cc' {
			o.cc = value
		}
		'cflags' {
			o.flags.add_text(value, .compile, al)
		}
		'ldflags' {
			o.flags.add_text(value, .link, al)
		}
		'os' {
			o.os = value
		}
		'arch' {
			o.arch = value
		}
		'prod' {
			o.prod = true
		}
		'no-parallel' {
			o.no_parallel = true
		}
		'no-dot-w' {
			o.no_dot_w = true
		}
		else {
			if !wlang.is_flag(name) {
				o.app_values << cli.Value{
					name:  name
					value: value
				}
			}
		}
	}
}

struct CLI {
	opts        Options
	flags       []string
	values      []cli.Value
	sub_command string // `run`, `test`, `fmt`, `self`, a target or `''`
	rest        []string
}

fn all_targets_flag_table(al mem.Allocator) []cli.Flag {
	out := wlang.flag_table(al)
	for t in targets.list(al) {
		for f in t.all_flags(al) {
			add_flag_once(&out, f)
		}
	}
	return out
}

fn target_flag_table(t &build.Target, al mem.Allocator) []cli.Flag {
	out := wlang.flag_table(al)
	for f in t.all_flags(al) {
		add_flag_once(&out, f)
	}
	return out
}

fn add_flag_once(flags &[]cli.Flag, f cli.Flag) {
	for x in flags {
		if x.name == f.name {
			if x.kind != f.kind {
				panic('(${@code.file}:${@code.line}) flag `-${f.name}` of two targets has two kinds')
			}
			return
		}
	}
	flags << f
}

// complete_target returns completions for `wlang complete -- <target> <words>`. I.e. the words after a <target> sub command.
fn complete_target(request []string, al mem.Allocator) !string {
	if request.len < 2 || request[0] != '--' {
		return error('usage: ${exe.name(al)} complete -- <target> <words>'@error)
	}
	t := build.target_of(targets.list(al), request[1]) or {
		return error('`${request[1]}` is not an app target of ${targets.names(al)}'@error)
	}
	target_completion := if t.completion != nil { t.completion(al) } else { complete.Command{name: t.name} }
	return target_completion.complete(request, allocator: al)
}

fn sub_commands(al mem.Allocator) []string {
	out := []string{@allocator: al}
	for name in ['run', 'test', 'fmt', 'self'] {
		out << name
	}
	for name in targets.names(al) {
		out << name
	}
	return out
}

fn parse_cli(args []string, al mem.Allocator) !CLI {
	all := []string{@allocator: al}
	for f in w_flags(al) {
		all << f
	}
	for arg in args {
		all << arg
	}
	p :: cli.parse(all, all_targets_flag_table(al), sub_commands: sub_commands(al), program: exe.name(al), allocator: al)!
	c := CLI{
		flags:       p.flags
		values:      p.values
		sub_command: p.sub_command
		rest:        p.rest
	}
	c.set_options(al)
	if t := build.target_of(targets.list(al), c.sub_command) {
		c.parse_target_args(&t, al)!
	}

	if t := app_target_of(&c, al) {
		cli.parse(all, target_flag_table(&t, al), sub_commands: sub_commands(al), program: exe.name(al), allocator: al) or {
			return error('${err.msg()}, the app flags of `-os ${t.name}` are in `${exe.name(al)} ${t.name} help`'@error)
		}
	}
	return c
}

// parse_target_args parses arguments after sub command `t`, a sub command of `t` or an app build.
// `wlang <target> [flags] [run] <input>` builds like `wlang [flags] -os <target> [run] <input>`.
fn (c &CLI) parse_target_args(t &build.Target, al mem.Allocator) ! {
	commands := target_commands(t, al)
	if c.rest.len == 0 || c.rest[0] == '-h' || c.rest[0] in commands {
		return
	}
	target_sub_commands := []string{@allocator: al}
	target_sub_commands << 'run'
	for name in commands {
		target_sub_commands << name
	}
	p := cli.parse(c.rest, target_flag_table(t, al), sub_commands: target_sub_commands, program: exe.name(al), allocator: al) or {
		return error('${err.msg()}, the app flags of `${t.name}` are in `${exe.name(al)} ${t.name} help`'@error)
	}
	for f in p.flags {
		c.flags << f
	}
	for v in p.values {
		c.values << v
	}
	if p.sub_command in commands {
		rest := []string{@allocator: al}
		rest << p.sub_command
		for arg in p.rest {
			rest << arg
		}
		c.rest = rest
	} else {
		c.flags << '-os'
		c.flags << t.name
		c.values << cli.Value{
			name:  'os'
			value: t.name
		}
		c.sub_command = p.sub_command
		c.rest = p.rest
	}
	c.set_options(al)
}

// target_commands returns names of sub commands of target `t`, like `doctor` of `wlang android doctor`.
fn target_commands(t &build.Target, al mem.Allocator) []string {
	out := []string{@allocator: al}
	if t.completion != nil {
		for command in t.completion(al).commands {
			out << command.name
		}
	}
	return out
}

fn w_flags(al mem.Allocator) []string {
	env := os.getenv('W_FLAGS', al) or { '' }
	return env.fields(al)
}

fn (c &CLI) set_options(al mem.Allocator) {
	c.opts = Options{
		define:     []string{@allocator: al}
		flags:      cc.make_flags(al)
		app_values: []cli.Value{@allocator: al}
	}
	for v in c.values {
		c.opts.set(v.name, v.value, al)
	}
	if c.sub_command == '' {
		c.opts.paths = c.rest
	}
}

fn (c &CLI) add_dot_w_flags(path string, dot_w_flags []string, al mem.Allocator) ! {
	p := cli.parse(dot_w_flags, all_targets_flag_table(al), program: exe.name(al), allocator: al) or {
		return error('dot w file ${path}: ${err.msg()}'@error)
	}
	if p.rest.len > 0 {
		return error('dot w file ${path}: `${p.rest[0]}` is not a flag'@error)
	}
	flags := []string{@allocator: al}
	values := []cli.Value{@allocator: al}
	for f in p.flags {
		flags << f
	}
	for f in c.flags {
		flags << f
	}
	for v in p.values {
		values << v
	}
	for v in c.values {
		values << v
	}
	c.flags = flags
	c.values = values
	c.set_options(al)
	table := if t := app_target_of(c, al) { target_flag_table(&t, al) } else { wlang.flag_table(al) }
	cli.parse(dot_w_flags, table, program: exe.name(al), allocator: al) or {
		return error('dot w file ${path}: ${err.msg()}'@error)
	}
}

fn main() {
	al := mem.default_allocator()
	args := arguments(al)

	if request := complete.request_args(args, allocator: al) {
		println(complete_target(request, al) or {
			eprintln(err.msg())
			exit(exit_code_cli_usage_error)
			return
		})
		return
	}
	cl := parse_cli(args.slice_view(1, args.len), al) or {
		eprintln(err.msg())
		exit(exit_code_cli_usage_error)
		return
	}

	dot_w := load_dot_w_flags(&cl, al)
	if dot_w.flags.len > 0 {
		cl.add_dot_w_flags(dot_w.path, dot_w.flags, al) or {
			eprintln(err.msg())
			exit(exit_code_cli_usage_error)
			return
		}
	}
	opt := cl.opts
	if opt.version || opt.help {
		run_wlang([if opt.version { '-version' } else { '-help' }], al) or {
			eprintln(err.msg())
			exit(1)
		}
		return
	}
	if app_target := app_target_of(&cl, al) {
		if app_target.unsupported != '' {
			eprintln(app_target.unsupported)
			exit(exit_code_cli_usage_error)
		}
		run_app_command(&cl, &app_target, dot_w, args, al) or {
			message.eprintln(.error, err.msg())
			exit(1)
		}
		return
	}
	if opt.app_values.len > 0 {
		eprintln('`-${opt.app_values[0].name}` is an app builder flag, it is only used with `-os <target>` app builds or `${exe.name(al)} <target> ...` of the targets ${targets.names(al)}')
		exit(exit_code_cli_usage_error)
	}

	wlang_args := []string{@allocator: al}
	wlang_args << '-no-dot-w'
	for f in dot_w.flags {
		wlang_args << f
	}
	for f in w_flags(al) {
		wlang_args << f
	}
	for i in 1..args.len {
		wlang_args << args[i]
	}
	os.unsetenv('W_FLAGS')
	run_wlang(wlang_args, al) or {
		eprintln(err.msg())
		exit(1)
	}
}

fn run_wlang(args []string, al mem.Allocator) ! {
	os.execvp(exe.w(allocator: al)!, args, al)!
}

fn dot_w_flags(f &dotw.DotWFile, name string, prod bool, al mem.Allocator) []string {
	out := f.flags(false, al)
	if name != '' {
		for flag in build.app_flags(f, al) {
			out << flag
		}
		for t in targets.list(al) {
			if t.name == name && t.dot_w_flags != nil {
				for flag in t.dot_w_flags(f, prod, al) {
					out << flag
				}
			}
		}
	}
	if prod {
		for flag in f.dot_w.w_flags.prod {
			out << flag.clone(al)
		}
	}
	return out
}

struct DotWFlags {
	path  string
	flags []string
}

fn input_of(cl &CLI) string {
	if cl.opts.interpret {
		return ''
	}
	if cl.sub_command == 'run' {
		if t := app_target_of(cl, context.temp_allocator) {
			r := split_app_run_args(cl, &t, context.temp_allocator) or { return '' }
			return r.input
		}
		return if cl.rest.len > 0 { cl.rest[0] } else { '' }
	}
	if cl.sub_command in targets.names(context.temp_allocator) {
		return '.'
	}
	if cl.sub_command == '' && cl.opts.paths.len > 0 {
		return cl.opts.paths[0]
	}
	return ''
}

fn load_dot_w_flags(cl &CLI, al mem.Allocator) DotWFlags {
	if cl.opts.no_dot_w || '-no-dot-w' in cl.rest || '-no-dot-w' in cl.opts.paths
		|| cl.sub_command in ['fmt', 'test', 'self'] {
		return DotWFlags{}
	}
	input := input_of(cl)
	if input == '' || !os.exists(input, al) {
		return DotWFlags{}
	}
	path := dotw.find(input, al)
	if path == '' {
		return DotWFlags{}
	}
	app_target := if t := app_target_of(cl, al) { t.name } else { '' }
	dot_w_file := dotw.load(path, al) or {
		message.eprintln(.error, err.msg())
		exit(exit_code_cli_usage_error)
		return DotWFlags{}
	}
	defer {
		dot_w_file.free()
	}
	flags := dot_w_flags(&dot_w_file, app_target, cl.opts.prod, al)

	cl_copy := *cl

	is_valid := true
	cl_copy.add_dot_w_flags(path, flags, al) or { is_valid = false }
	if is_valid {
		selected := if t := app_target_of(&cl_copy, al) { t.name } else { '' }
		if selected != app_target || cl_copy.opts.prod != cl.opts.prod {
			flags = dot_w_flags(&dot_w_file, selected, cl_copy.opts.prod, al)
		}
	}
	message.eprintln(.notice, 'using dot w file ${path}\n      flags: ${flags.join(' ', al)}'@(al))
	return DotWFlags{
		path:  path
		flags: flags
	}
}

fn app_target_of(cl &CLI, al mem.Allocator) ?build.Target {
	all := targets.list(al)
	if t := build.target_of(all, cl.sub_command) {
		return t
	}
	if t := build.target_of(all, cl.opts.os) {
		if is_app_build(cl, &t) {
			return t
		}
	}
	return none
}

fn is_app_build(cl &CLI, t &build.Target) bool {
	for v in cl.opts.app_values {
		if v.name == 'package' {
			return true
		}
	}
	at := wlang.target_of(t.name, context.temp_allocator) or { return false }
	return at.is_app_build(cl.opts.output, cl.sub_command == 'run')
}

fn run_app_command(cl &CLI, t &build.Target, dot_w DotWFlags, args []string, al mem.Allocator) ! {
	opt := cl.opts
	input := ''
	extra := []string{@allocator: al}
	app_values := []cli.Value{@allocator: al}
	for v in opt.app_values {
		app_values << v
	}
	if cl.sub_command == 'run' {
		r := split_app_run_args(cl, t, al)!
		for v in r.values {
			app_values << v
		}
		input = r.input
		extra = r.extra
	} else if cl.sub_command == '' && opt.paths.len > 0 {
		input = opt.paths[0]
		extra = opt.paths.slice_clone(1, opt.paths.len, al)
	}
	archs := []string{@allocator: al}
	if opt.arch != '' {
		archs << opt.arch
	}
	inv := build.Invocation{
		exe_name:    exe.name(al)
		version:     version_info
		wlang:       exe.w(allocator: al)!
		w_root:      exe.root(allocator: al)!
		args:        args
		app_values:  app_values
		is_run:      cl.sub_command == 'run'
		input:       input
		extra_args:  extra
		output:      opt.output
		prod:        opt.prod
		flags:       opt.flags
		defines:     opt.define
		archs:       archs
		cc:          opt.cc
		no_parallel: opt.no_parallel
		dot_w_file:  dot_w.path
		dot_w_args:  dot_w.flags
		plugins:     t.plugins
		allocator:   al
	}
	if cl.sub_command == t.name {
		if cl.rest.len == 0 || cl.rest[0] in ['help', '-h'] {
			println(cli.usage('${t.usage(inv.exe_name, al)}\n\nApp flags:'@(al), t.all_flags(al), al))
			return
		}
		t.command(&inv, cl.rest[0], cl.rest.slice_clone(1, cl.rest.len, al))!
		return
	}
	build.build_artifact(&inv, t)!
}

struct AppRunArgs {
	values []cli.Value // app flags before the input
	input  string
	extra  []string // arguments after the input
}

fn split_app_run_args(cl &CLI, t &build.Target, al mem.Allocator) !AppRunArgs {
	p := cli.parse(cl.rest, t.all_flags(al), program: exe.name(al), allocator: al) or {
		return error('${err.msg()}\n(flags of `${exe.name(al)}` go before `run`, app flags may also come after it)'@error)
	}
	return AppRunArgs{
		values: p.values
		input:  if p.rest.len > 0 { p.rest[0] } else { '' }
		extra:  if p.rest.len > 1 { p.rest.slice_clone(1, p.rest.len, al) } else { []string{@allocator: al} }
	}
}
