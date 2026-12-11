// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.bytecode.vm
$import w.code
$import w.errors
$import w.iostream
$import w.cc
$import w.cgen
$import w.target
$import w.cli
$import w.dotw
$import w.exe
$import w.wlang
$import w.doctor
$import complete
$import readline
$import term
$import term.message
$import time
$import w.ast
$import w.lexer
$import w.parser
$import w.facts
$import w.types
$import w.token
$import strings

version_info :: $run wlang.version_string()
exit_code_cli_usage_error :: 64 // "Command-line usage error"
c_default_backend :: w.Backend.c // backend used if `-b` is not passed explicitly

@[params]
struct VMConfig {
	dump                 bool
	backtrace            bool
	no_parallel          bool
	prod                 bool
	defines              #[string]string
	comptime_backend     w.Backend
	has_comptime_backend bool
	allocator            mem.Allocator
}

@[params]
struct CConfig {
	runtime_backend      w.Backend
	program_args         []string
	defines              #[string]string
	backtrace            bool
	no_parallel          bool
	cc                   string // for explicitly setting the used C compiler
	flags                cc.Flags // `-cflags` and `-ldflags`
	show_cc              bool
	prod                 bool
	comptime_backend     w.Backend
	has_comptime_backend bool
	bake_args            bool = true // bake `__w_args` (false for `-o` binaries that use *runtime* C argv/argc)
	lib_name             string // `-shared` library file name
	output               string // path of the binary (`-o`), `''` builds in the work directory
	allocator            mem.Allocator
}

struct Options {
	dump             bool
	backtrace        bool
	help             bool
	load             []string
	define           []string
	no_parallel      bool
	paths            []string // the input and the program arguments, without a sub command
	interpret        bool
	save_bc          string
	load_bc          string
	output           string
	backend          string // 'vm' = bytecode VM, 'c'/'C' = transpile to C99, `c_default_backend` if empty
	cc               string
	flags            cc.Flags // `-cflags` and `-ldflags`
	show_cc          bool
	os               string
	arch             string
	comptime_backend string
	prod             bool
	no_bounds        bool
	shared           bool
	version          bool
	no_dot_w         bool // ignore `.w` files
}

// set sets option of the flag named `name` (a `wlang.flags` name) to `value`.
fn (o &Options) set(name string, value string, al mem.Allocator) {
	if name == 'help' {
		o.help = true
	} else if name == 'version' {
		o.version = true
	} else if name == 'interpret' {
		o.interpret = true
	} else if name == 'backend' {
		o.backend = value
	} else if name == 'output' {
		o.output = value
	} else if name == 'define' {
		o.define << value
	} else if name == 'load' {
		o.load << value
	} else if name == 'cc' {
		o.cc = value
	} else if name == 'cflags' {
		o.flags.add_text(value, .compile, al)
	} else if name == 'ldflags' {
		o.flags.add_text(value, .link, al)
	} else if name == 'show-cc' {
		o.show_cc = true
	} else if name == 'os' {
		o.os = value
	} else if name == 'arch' {
		o.arch = value
	} else if name == 'comptime-backend' {
		o.comptime_backend = value
	} else if name == 'prod' {
		o.prod = true
	} else if name == 'backtrace' {
		o.backtrace = true
	} else if name == 'no-bounds-checking' {
		o.no_bounds = true
	} else if name == 'shared' {
		o.shared = true
	} else if name == 'dump' {
		o.dump = true
	} else if name == 'no-parallel' {
		o.no_parallel = true
	} else if name == 'save-bc' {
		o.save_bc = value
	} else if name == 'load-bc' {
		o.load_bc = value
	} else if name == 'no-dot-w' {
		o.no_dot_w = true
	} else {
		panic('(${@code.file}:${@code.line}) unhandled flag `-${name}`')
	}
}

// CLI is the parsed command line of `wlang`.
struct CLI {
	opts        Options
	flags       []string // the `wlang` flags as given (`.w` and `W_FLAGS` first), to pass them on to another `wlang`
	dot_w_flags []string // the flags of the `.w` file, the first ones of `flags`
	sub_command string // `run`, `test`, `fmt`, `self`, or `''`
	rest        []string // everything after the sub command (or from the first non flag on), `wlang` does not parse it
}

// parse_cli parses `args` and any `dot_w_flags`/`.w` file directives, `W_FLAGS` and the command line `args` (minus executable).
// parse_cli resolves flags in the following order, this means *later* occuring flags will override any *earlier* occuring flags:
// * flags provided in "dot W" / `.w` files
// * flags sat in `W_FLAGS`
// * flags provided via the command line `args`
// This means command line args will thus override any flags sat in `W_FLAGS`, which will override any flags sat in any `.w` files.
fn parse_cli(args []string, dot_w_flags []string, al mem.Allocator) !CLI {
	all := []string{@allocator: al}
	for f in dot_w_flags {
		all << f
	}
	env := os.getenv('W_FLAGS', al) or { '' }
	for f in os.shell_words(env, allocator: al) {
		all << f
	}
	for arg in args {
		all << arg
	}
	p :: cli.parse(all, wlang.flag_table(al), sub_commands: wlang.sub_commands(al), program: exe.name(al), allocator: al)!
	c := CLI{
		opts:        Options{
			load:   []string{@allocator: al}
			define: []string{@allocator: al}
			flags:  cc.make_flags(al)
		}
		flags:       p.flags
		dot_w_flags: dot_w_flags
		sub_command: p.sub_command
		rest:        p.rest
	}
	for v in p.values {
		c.opts.set(v.name, v.value, al)
	}
	if c.sub_command == '' {
		c.opts.paths = c.rest
	}
	return c
}

// find_dot_w returns the `.w` file "closest" to input (`cl.input`), or an empty string.
fn find_dot_w(cl &CLI, al mem.Allocator) string {
	if cl.opts.no_dot_w || cl.opts.interpret || '-no-dot-w' in cl.rest {
		return ''
	}
	input := if cl.sub_command == 'run' && cl.rest.len > 0 {
		cl.rest[0]
	} else if cl.sub_command == '' && cl.opts.paths.len > 0 {
		cl.opts.paths[0]
	} else {
		''
	}
	if input == '' || !os.exists(input, al) {
		return ''
	}
	return dotw.find(input, al)
}

// with_dot_w returns the command line `args` (minus executable) parsed *using* any flags of a `.w` file `path`.
// See also: `parse_cli`
fn with_dot_w(path string, prod bool, target_os string, args []string, al mem.Allocator) !CLI {
	dot_w_file := dotw.load(path, al)!
	flags := dot_w_file.flags(prod, target_os, al)
	dot_w_file.free()
	p := cli.parse(flags, wlang.flag_table(al), program: exe.name(al), allocator: al) or {
		return error('dot w file ${path}: ${err.msg()}'@error)
	}
	if p.rest.len > 0 {
		return error('dot w file ${path}: `${p.rest[0]}` is not a flag'@error)
	}
	c := parse_cli(args, flags, al)!
	if c.opts.prod != prod || c.opts.os != target_os {
		return with_dot_w(path, c.opts.prod, c.opts.os, args, al)
	}
	return c
}

// usage returns the `wlang -h` text.
fn usage(al mem.Allocator) string {
	exe_name :: exe.name(al)
	return cli.usage('Usage: ${exe_name} [flags] run <file.w | dir> [program arguments]
       ${exe_name} [flags] -o <output> <file.w | dir>
       ${exe_name} [flags] -e <code> [program arguments]
       ${exe_name} [flags] test [test runner flags] <dirs or files>
       ${exe_name} fmt [-w | -verify] <file.w | dir> ...
       ${exe_name} [flags] self  (rebuild `${exe_name}` itself from `wlang.w`)
       ${exe_name} doctor [-json] [-strict]  (information about `${exe_name}` and the tools it uses)
       ${exe_name} [flags]  (REPL)
       ${exe_name} complete setup <bash|zsh|fish|powershell>  (shell completion script)
       ${exe_name} [flags] -os <target> [-o <package>] [run] <input> [app flags]  (app builds)
       ${exe_name} <target> [flags] [app flags] [run] <input>  (app builds, same as `-os <target>`)
       ${exe_name} <target> help  (sub commands and app flags of a target: ${wlang.names(al).join(', ', al)})

Flags (also read from `W_FLAGS`, a repeated flag takes the last value):', wlang.flag_table(al), al)
}

// run_test_sub_command runs `cmd/wtest` (building it first if needed) with the arguments after `test`.
fn run_test_sub_command(cl &CLI, al mem.Allocator) ! {
	wlang_exe := exe.w(allocator: al)!

	cmd_dir := find_cmd_dir(wlang_exe, 'wtest.w', al)!
	wtest_src := os.join_path(cmd_dir, 'wtest.w', al)
	wtest := os.join_path(cmd_dir, 'wtest', al)
	sources := os.walk_ext(os.join_path(cmd_dir, '..', 'modules', 'w', 'test', al), '.w', allocator: al)
	sources << wlang_exe
	sources << wtest_src
	if is_outdated(wtest, sources, al) {
		// `cmd/wtest` is built with the C compiler the tests use
		build := []string{@allocator: al}
		build << wlang_exe
		if cl.opts.cc != '' {
			build << '-cc'
			build << cl.opts.cc
		}
		// one `-cflags` and one `-ldflags` keep the user flags together, like `-include <file>`
		flags :: cl.opts.flags
		compile_args := flags.compile_args(al)
		for source in flags.sources {
			compile_args << source
		}
		if compile_args.len > 0 {
			build << '-cflags'
			build << os.shell_text(compile_args, al)
		}
		link_args :: flags.link_args([]string{}, al)
		if link_args.len > 0 {
			build << '-ldflags'
			build << os.shell_text(link_args, al)
		}
		for arg in ['-b', 'c', '-o', wtest, wtest_src] {
			build << arg
		}
		res :: os.run(build, allocator: al)
		if res.exit_code != 0 {
			return error('building ${wtest} failed:\n${res.output}'@error)
		}
	}
	quoted := []string{cap: cl.flags.len, @allocator: al}
	for f in cl.flags {
		quoted << os.quoted_path(f, al)
	}
	os.setenv('W_TEST_WFLAGS', quoted.join(' ', al), true)
	os.execvp(wtest, cl.rest, al)!
}

// find_cmd_dir returns the directory of the source `file` of a tool of `wlang`: beside `wlang`, in `./cmd` or in
// `<root>/cmd`.
fn find_cmd_dir(wlang_exe string, file string, al mem.Allocator) !string {
	root := exe.root(allocator: al) or { os.getwd(al) }
	cmd_dirs :: [os.dir(wlang_exe, al), os.join_path(os.getwd(al), 'cmd', al), os.join_path(root, 'cmd', al)]
	for d in cmd_dirs {
		if os.is_file(os.join_path(d, file, al), al) {
			return d
		}
	}
	return error('`${file}` not found beside `${exe.name(al)}`, in `./cmd` or in `${root}/cmd`'@error)
}

// is_outdated returns `true` if the executable `path` does not exist or one of `sources` is newer.
fn is_outdated(path string, sources []string, al mem.Allocator) bool {
	mod :: if os.exists(path, al) { os.file_last_mod_unix(path, al) } else { i64(0) }
	for src in sources {
		if os.file_last_mod_unix(src, al) > mod {
			return true
		}
	}
	return false
}

// is_for_wbuild returns `true` if `cmd/wbuild` runs the command line `cl`: `wlang <target> ...` or an app build.
fn is_for_wbuild(cl &CLI) bool {
	if _ := wlang.target_of(cl.sub_command) {
		return true
	}
	if t := wlang.target_of(cl.opts.os) {
		return t.is_app_build(cl.opts.output, cl.sub_command == 'run')
	}
	return false
}

// run_wbuild runs `cmd/wbuild` (building it first if needed) with the command line `args` of `wlang`.
fn run_wbuild(args []string, al mem.Allocator) ! {
	wlang_exe := exe.w(allocator: al)!
	cmd_dir := find_cmd_dir(wlang_exe, 'wbuild.w', al)!
	wbuild_src := os.join_path(cmd_dir, 'wbuild.w', al)
	wbuild := os.join_path(cmd_dir, 'wbuild', al)
	// `w.build`, its targets and the plugins shipped with W are compiled into `wbuild`
	sources := os.walk_ext(os.join_path(cmd_dir, '..', 'modules', al), '.w', allocator: al)
	sources << wlang_exe
	sources << wbuild_src
	if is_outdated(wbuild, sources, al) {
		// built beside it and moved, other `wlang`s may run `wbuild` meanwhile
		tmp := '${wbuild}_${os.getpid()}'@(al)
		w_flags := os.getenv('W_FLAGS', al) or { '' }
		os.unsetenv('W_FLAGS')
		res :: os.run([wlang_exe, '-no-dot-w', '-b', 'c', '-o', tmp, wbuild_src], allocator: al)
		if w_flags != '' {
			os.setenv('W_FLAGS', w_flags, true)
		}
		if res.exit_code != 0 {
			os.rm(tmp, al) or {}
			return error('building ${wbuild} failed:\n${res.output}'@error)
		}
		os.mv(tmp, wbuild, al)!
	}
	os.execvp(wbuild, args.slice_clone(1, args.len, al), al)!
}

// completion returns the shell completion of `wlang` own arguments.
// NOTE: sub commands complete themselves via `handle_completions`
fn completion(al mem.Allocator) complete.Command {
	w_files := complete.Arg{
		extensions: ['.w']
	}
	out := complete.Command{
		name:     exe.name(al)
		flags:    []complete.Flag{@allocator: al}
		commands: [
			complete.Command{name: 'run', help: 'run a W program', args: w_files, has_program_args: true},
			complete.Command{name: 'test', help: 'run `_test.w` files', args: w_files},
			complete.Command{name: 'fmt', help: 'format W code', flags: [complete.Flag{name: '-w', help: 'write the formatted code to the files'}, complete.Flag{name: '-verify', help: 'exit with 1 if a file is not formatted'}, complete.Flag{name: '-help', short: '-h', help: 'show the help'}], args: w_files},
			complete.Command{name: 'self', help: 'rebuild `wlang` itself'},
			complete.Command{name: 'doctor', help: 'display information about `wlang` and the tools it uses', flags: [complete.Flag{name: '-json', help: 'print the information as JSON'}, complete.Flag{name: '-strict', help: 'exit with 1 if an error is found'}]},
		]
		args:     w_files
	}
	for f in wlang.flags {
		out.flags << complete.Flag{
			name:    '-${f.name}'@(al)
			short:   if f.short != '' { '-${f.short}'@(al) } else { '' }
			help:    f.help
			has_arg: f.kind != .toggle
			arg:     complete.parse_arg(f.complete, al)
		}
	}
	for name in wlang.names(al) {
		out.commands << complete.Command{
			name: name
			help: 'sub commands of `${name}` app builds'@(al)
		}
	}
	return out
}

// handle_completions handles incoming completion requests of `wlang complete <request>`.
// `cmd/wbuild` completes words after an app target sub command.
fn handle_completions(exe_path string, request []string, al mem.Allocator) {
	wlang_completion := completion(al)
	if request.len > 0 && request[0] == '--' {
		words := request.slice_view(1, request.len)
		if index := wlang_completion.sub_command_index(words, allocator: al) {
			if words[index] in wlang.names(al) {
				wbuild_args := []string{@allocator: al}
				wbuild_args << exe_path
				wbuild_args << 'complete'
				wbuild_args << '--'
				for i in index..words.len {
					wbuild_args << words[i]
				}
				run_wbuild(wbuild_args, al) or {
					eprintln(err.msg())
					exit(1)
				}
				return
			}
		}
	}
	println(wlang_completion.complete(request, allocator: al) or {
		eprintln(err.msg())
		exit(exit_code_cli_usage_error)
		return
	})
}

@[noreturn]
fn exit_with_cli_error(msg string, args []string, al mem.Allocator) {
	if msg.contains('unknown flag') {
		run_wbuild(args, al) or { eprintln('${msg}\n(${err.msg()})'@(al)) }
	} else {
		eprintln(msg)
	}
	exit(exit_code_cli_usage_error)
}

fn self_source(wlang_exe string, al mem.Allocator) !string {
	src := os.join_path(os.dir(wlang_exe, al), 'wlang.w', al)
	if !os.is_file(src, al) {
		return error('`${exe.name(al)} self`: `${src}` not found beside `${wlang_exe}`'@error)
	}
	return src
}

fn replace_file(src string, dst string, al mem.Allocator) ! {
	$if @os.windows {
		dst_old := '${dst}.old'@(al)
		if os.exists(dst_old, al) {
			os.rm(dst_old, al)!
		}
		os.mv(dst, dst_old, al)!
		move_file(src, dst, al) or {
			os.mv(dst_old, dst, al) or {}
			return err
		}
	} $else {
		move_file(src, dst, al)!
	}
}

fn move_file(src string, dst string, al mem.Allocator) ! {
	os.mv(src, dst, al) or {
		dst_new := '${dst}.new'@(al)
		os.mv_by_cp(src, dst_new, allocator: al)!
		os.mv(dst_new, dst, al)!
	}
}

fn parse_defines(raw []string, al mem.Allocator) #[string]string {
	defines := #[string]string{@allocator: al}
	for d in raw {
		eq := d.index_u8(`=`)
		if eq > 0 {
			defines[d.substr(0, eq, al)] = d.substr(eq + 1, int(d.len), al)
		} else {
			defines[d] = 'true'
		}
	}
	return defines
}

// backend_from returns the `w.Backend` named `name`.
fn backend_from(name string) ?w.Backend {
	if name == 'vm' {
		return .vm
	}
	if name == 'c' {
		return .c
	}
	if name == 'jit' {
		return .jit
	}
	if name == 'wasm' {
		return .wasm
	}
	return none
}

// glibc `mallopt` parameters (`<malloc.h>`)
// c_m_trim_threshold :: -1
// c_m_top_pad :: -2
// c_m_mmap_threshold :: -3
//
// $if @os.linux {
// 	fn c_mallopt(param int, value int) int $foreign libc 'mallopt'
// }

// tune_malloc keeps the memory a compile frees for its next allocations. By default glibc gives big blocks back
// to the OS at once, and the growing arrays of a compile pay a page fault for all pages again.
// fn tune_malloc() {
// 	$if @os.linux {
// 		c_mallopt(c_m_mmap_threshold, 33554432)
// 		c_mallopt(c_m_trim_threshold, 1073741824)
// 		c_mallopt(c_m_top_pad, 67108864)
// 	}
// }

fn main() {
	// tune_malloc() // TODO: may or may not be worth the complexity - also see process_nix / posix_* functions
	al := mem.default_allocator()
	// `cli_arena` allocates the command line and what is derived from it, all of it lives as long as `main`
	cli_arena := mem.make_arena(grow: true)
	defer {
		cli_arena.free()
	}
	cli_alloc := cli_arena.allocator()
	// `wlang` is *the* W executable. Setting it here allows for child processes to locate it via `W_EXE`
	// TODO: this is not as straightforward as first thought. Maybe `exe.w` should be different?
	exe.w(setenv: true, allocator: cli_alloc) or { panic(err.msg()) }
	exe.root(setenv: true, allocator: cli_alloc) or { '' }

	args := arguments(cli_alloc)
	if request := complete.request_args(args, allocator: cli_alloc) {
		handle_completions(args[0], request, al)
		return
	}
	cl := parse_cli(args.slice_view(1, args.len), []string{}, cli_alloc) or {
		exit_with_cli_error(err.msg(), args, al)
		return
	}

	dot_w := find_dot_w(&cl, cli_alloc)
	if dot_w != '' {
		cl = with_dot_w(dot_w, cl.opts.prod, cl.opts.os, args.slice_view(1, args.len), cli_alloc) or {
			exit_with_cli_error(err.msg(), args, al)
			return
		}
	}
	opt := cl.opts
	if opt.version {
		println(version_info)
		exit(0)
	}
	if opt.help {
		println(usage(cli_alloc))
		exit(0)
	}
	if is_for_wbuild(&cl) {
		run_wbuild(args, al) or {
			eprintln(err.msg())
			exit(1)
		}
		return
	}
	if dot_w != '' {
		// NOTE: `.w` files ares hidden so if one is used it should ALWAYS notify users somehow
		message.eprintln(.notice, 'using dot w file ${dot_w}\n      flags: ${cl.dot_w_flags.join(' ', cli_alloc)}'@(cli_alloc))
	}
	if cl.sub_command == 'doctor' {
		run_doctor_sub_command(cl.rest, al) or {
			eprintln(err.msg())
			exit(1)
		}
		return
	}
	if cl.sub_command == 'fmt' {
		run_fmt_sub_command(cl.rest, al) or {
			eprintln('fmt failed:')
			eprintln(err.msg())
			exit(1)
		}
		return
	}
	if cl.sub_command == 'test' {
		run_test_sub_command(&cl, al) or {
			eprintln('test failed:\n${err.msg()}'@(al))
			exit(1)
		}
		return
	}
	is_run :: cl.sub_command == 'run'
	self_target := '' // `wlang` that `wlang self` replaces
	if cl.sub_command == 'self' {
		if cl.rest.len > 0 || opt.output != '' || opt.interpret {
			exe_name := exe.name(al)
			eprintln('`${exe_name} self` takes no input, `-o` or `-e`. Usage: ${exe_name} [flags] self'@(al))
			exit(exit_code_cli_usage_error)
		}
		self_target = exe.w(allocator: cli_alloc) or {
			eprintln(err.msg())
			exit(1)
			return
		}
		src :: self_source(self_target, cli_alloc) or {
			eprintln(err.msg())
			exit(1)
			return
		}
		opt.paths = []string{@allocator: cli_alloc}
		opt.paths << src
		exe_ext :: $if @os.windows { '.exe' } $else { '' }
		opt.output = os.join_path(os.w_tmp_dir(cli_alloc), 'wlang_self_${os.getpid()}${exe_ext}'@(cli_alloc), cli_alloc)
	}
	if opt.save_bc != '' && opt.load_bc != '' {
		eprintln('-save-bc and -load-bc are mutually exclusive')
		exit(exit_code_cli_usage_error)
	}
	if opt.output != '' && (opt.save_bc != '' || opt.load_bc != '') {
		eprintln('-o/-output can not be combined with -save-bc or -load-bc')
		exit(exit_code_cli_usage_error)
	}
	defines := parse_defines(opt.define, cli_alloc)
	if opt.backtrace {
		defines[w.c_backtrace_define] = 'true'
	}
	if opt.no_bounds {
		defines[w.c_no_bounds_checking_define] = 'true'
	}
	if opt.shared {
		if is_run || opt.output == '' || opt.output.ends_with('.wbc') || opt.output.ends_with('.wasm')
			|| (opt.backend != '' && opt.backend != 'c' && opt.backend != 'C') {
			eprintln('-shared only builds a C backend library or C source with -o, running it is not supported')
			exit(exit_code_cli_usage_error)
		}
		defines[w.c_shared_define] = 'true'
	}
	if opt.os != '' {
		names := []string{cap: cgen.target_oses.len, @allocator: cli_alloc}
		for name in cgen.target_oses {
			names << name
		}
		if opt.os !in names {
			eprintln('unknown -os "${opt.os}" (use one of ${names.join(', ', al)})')
			exit(exit_code_cli_usage_error)
		}
		if cgen.is_cross_os(opt.os) && (is_run || opt.output == '' || opt.output.ends_with('.wbc')) {
			eprintln('-os ${opt.os} only builds executables or C source with -o, running them is not supported')
			exit(exit_code_cli_usage_error)
		}
		defines[w.c_target_os_define] = opt.os
	}
	if opt.arch != '' {
		arch_names := []string{cap: target.arches.len, @allocator: cli_alloc}
		for name in target.arches {
			arch_names << name
		}
		if opt.arch !in arch_names {
			eprintln('unknown -arch "${opt.arch}" (use one of ${arch_names.join(', ', al)})')
			exit(exit_code_cli_usage_error)
		}
		if cgen.is_cross_arch(opt.arch) && (is_run || opt.output == '' || opt.output.ends_with('.wbc')) {
			eprintln('-arch ${opt.arch} only builds executables or C source with -o, running them is not supported')
			exit(exit_code_cli_usage_error)
		}
		defines[w.c_target_arch_define] = opt.arch
	}
	if opt.load_bc != '' {
		if opt.paths.len > 0 {
			eprintln('-load-bc does not accept a source path (got: ${opt.paths.join(', ', al)})')
			exit(exit_code_cli_usage_error)
		}
		load_bc(opt.load_bc,
			dump:        opt.dump
			backtrace:   opt.backtrace
			no_parallel: opt.no_parallel
			defines:     defines
			allocator:   al
		) or {
			eprintln('load-bc failed:\n${err.msg()}')
			exit(1)
		}
		return
	}
	file_path_or_code := ''
	program_args := []string{@allocator: cli_alloc}
	if is_run {
		// The input (file or code string) is the arg right after `run` and can not, currently, start with `-`.
		if cl.rest.len == 0 {
			exe_name :: exe.name(al)
			eprintln('`${exe_name} run` requires a file or code argument. Usage: ${exe_name} <flags> run <file.w> [args]'@(al))
			exit(exit_code_cli_usage_error)
		}
		file_path_or_code = cl.rest[0]
		if file_path_or_code.starts_with('-') {
			eprintln('flags must appear before `run`; found `${file_path_or_code}` after `run`. Usage: ${exe.name(al)} <flags> run <file.w> [args]')
			exit(exit_code_cli_usage_error)
		}
		program_args = cl.rest.slice_clone(1, cl.rest.len, cli_alloc)
		// NOTE: uncomment to error on omitted `-b` + `run` ...
		// if opt.backend == '' {
		// 	exe_name :: exe.name(al)
		// 	eprintln('`${exe_name} run` requires a backend. Usage: ${exe_name} -b <vm|c|jit|wasm> <flags> run <file.w> [args]'@(al))
		// 	exit(exit_code_cli_usage_error)
		// }
	} else {
		if opt.paths.len == 0 {
			if opt.output != '' {
				eprintln('-o/-output requires an input file. Usage: ${exe.name(al)} -o <path> <file.w>'@(al))
				exit(exit_code_cli_usage_error)
			}
			run_repl(opt, al) or {
				eprintln(err.msg())
				exit(1)
			}
			return
		}
		if !opt.interpret && opt.output == '' {
			eprintln('use `${exe.name(al)} run <file.w>` to build and run W programs'@(al))
			exit(exit_code_cli_usage_error)
		}
		file_path_or_code = opt.paths[0]
		program_args = opt.paths.slice_clone(1, opt.paths.len, cli_alloc)
	}
	if !opt.interpret && os.is_dir(file_path_or_code, cli_alloc) {
		file_path_or_code = wlang.find_main_file(file_path_or_code, cli_alloc) or {
			eprintln(err.msg())
			exit(exit_code_cli_usage_error)
			return
		}
	}
	backend := c_default_backend
	if opt.backend != '' {
		backend = backend_from(opt.backend) or {
			eprintln('unknown backend "${opt.backend}" (use `vm`, `c`, `jit` or `wasm`)')
			exit(exit_code_cli_usage_error)
			return
		}
	} else if opt.output.ends_with('.wbc') {
		backend = .vm
	}
	if opt.output.ends_with('.wasm') {
		backend = .wasm
	}
	comptime_backend := w.Backend.vm
	has_comptime_backend := false
	if opt.comptime_backend != '' {
		comptime_backend = backend_from(opt.comptime_backend) or {
			eprintln('unknown comptime backend "${opt.comptime_backend}" (use `vm`, `c` or `jit`)')
			exit(exit_code_cli_usage_error)
			return
		}
		if comptime_backend == .wasm {
			eprintln('the `wasm` backend can not run compile time code (use `vm`, `c` or `jit`)')
			exit(exit_code_cli_usage_error)
		}
		has_comptime_backend = true
	}
	if !opt.interpret && os.is_file(file_path_or_code, cli_alloc) {
		arg_list := []string{@allocator: cli_alloc}
		arg_list << file_path_or_code
		for a in program_args {
			arg_list << a
		}
		defines[w.c_program_args_define] = arg_list.join('\n', cli_alloc)
		w_in := w.Input{
			source: file_path_or_code
			type:   .file
		}
		if opt.output != '' {
			build_to_output(w_in,
				out:                  opt.output
				backend:              backend
				is_run:               is_run
				program_args:         program_args
				defines:              defines
				dump:                 opt.dump
				backtrace:            opt.backtrace
				no_parallel:          opt.no_parallel
				cc:                   opt.cc
				flags:                opt.flags
				show_cc:              opt.show_cc
				prod:                 opt.prod
				comptime_backend:     comptime_backend
				has_comptime_backend: has_comptime_backend
				allocator:            al
			) or {
				eprintln('output failed:\n${err.msg()}')
				exit(1)
			}
			if self_target != '' {
				replace_file(opt.output, self_target, cli_alloc) or {
					eprintln('`${exe.name(al)} self`: moving `${opt.output}` to `${self_target}` failed:\n${err.msg()}')
					exit(1)
				}
			}
			return
		}
		match backend {
			.c {
				run_c(w_in,
					runtime_backend:      backend
					program_args:         program_args
					defines:              defines
					backtrace:            opt.backtrace
					no_parallel:          opt.no_parallel
					cc:                   opt.cc
					flags:                opt.flags
					show_cc:              opt.show_cc
					prod:                 opt.prod
					comptime_backend:     comptime_backend
					has_comptime_backend: has_comptime_backend
					allocator:            al
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.jit {
				run_jit(w_in,
					backtrace:            opt.backtrace
					no_parallel:          opt.no_parallel
					defines:              defines
					prod:                 opt.prod
					comptime_backend:     comptime_backend
					has_comptime_backend: has_comptime_backend
					allocator:            al
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.wasm {
				run_wasm(w_in, file_path_or_code, program_args,
					no_parallel:          opt.no_parallel
					defines:              defines
					prod:                 opt.prod
					comptime_backend:     comptime_backend
					has_comptime_backend: has_comptime_backend
					allocator:            al
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.vm { // fall through to the bytecode VM below
			}
		}
		if opt.save_bc != '' {
			save_bc(w_in, opt.save_bc,
				dump:                 opt.dump
				backtrace:            opt.backtrace
				no_parallel:          opt.no_parallel
				defines:              defines
				prod:                 opt.prod
				comptime_backend:     comptime_backend
				has_comptime_backend: has_comptime_backend
				allocator:            al
			) or {
				eprintln('save-bc failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		run(w_in,
			dump:                 opt.dump
			backtrace:            opt.backtrace
			no_parallel:          opt.no_parallel
			defines:              defines
			prod:                 opt.prod
			comptime_backend:     comptime_backend
			has_comptime_backend: has_comptime_backend
			allocator:            al
		) or {
			eprintln('${w.c_compilation_failed}\n${err.msg()}')
			exit(1)
		}
	} else {
		if !opt.interpret && file_path_or_code.ends_with('.w') {
			eprintln('It looks like you are trying to compile a file that does not exist. Use `${exe.name(al)} -e` to force W into interpreter mode'@(al))
			exit(1)
		}
		arg_list := []string{@allocator: cli_alloc}
		arg_list << exe.name(cli_alloc)
		for a in program_args {
			arg_list << a
		}
		defines[w.c_program_args_define] = arg_list.join('\n', cli_alloc)
		w_in := w.Input{
			source: file_path_or_code
			type:   .code
		}
		if opt.output != '' {
			build_to_output(w_in,
				out:                  opt.output
				backend:              backend
				is_run:               is_run
				program_args:         program_args
				defines:              defines
				dump:                 opt.dump
				backtrace:            opt.backtrace
				no_parallel:          opt.no_parallel
				cc:                   opt.cc
				flags:                opt.flags
				show_cc:              opt.show_cc
				prod:                 opt.prod
				comptime_backend:     comptime_backend
				has_comptime_backend: has_comptime_backend
				allocator:            al
			) or {
				eprintln('output failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		match backend {
			.c {
				run_c(w_in,
					runtime_backend:      backend
					program_args:         program_args
					defines:              defines
					backtrace:            opt.backtrace
					no_parallel:          opt.no_parallel
					cc:                   opt.cc
					flags:                opt.flags
					show_cc:              opt.show_cc
					prod:                 opt.prod
					comptime_backend:     comptime_backend
					has_comptime_backend: has_comptime_backend
					allocator:            al
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.jit {
				run_jit(w_in,
					backtrace:            opt.backtrace
					no_parallel:          opt.no_parallel
					defines:              defines
					prod:                 opt.prod
					comptime_backend:     comptime_backend
					has_comptime_backend: has_comptime_backend
					allocator:            al
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.wasm {
				run_wasm(w_in, exe.name(cli_alloc), program_args,
					no_parallel:          opt.no_parallel
					defines:              defines
					prod:                 opt.prod
					comptime_backend:     comptime_backend
					has_comptime_backend: has_comptime_backend
					allocator:            al
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.vm { // fall through to the bytecode VM below
			}
		}
		if opt.save_bc != '' {
			save_bc(w_in, opt.save_bc,
				dump:                 opt.dump
				backtrace:            opt.backtrace
				no_parallel:          opt.no_parallel
				defines:              defines
				prod:                 opt.prod
				comptime_backend:     comptime_backend
				has_comptime_backend: has_comptime_backend
				allocator:            al
			) or {
				eprintln('save-bc failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		run(w_in,
			dump:                 opt.dump
			backtrace:            opt.backtrace
			no_parallel:          opt.no_parallel
			defines:              defines
			prod:                 opt.prod
			comptime_backend:     comptime_backend
			has_comptime_backend: has_comptime_backend
			allocator:            al
		) or {
			eprintln('${w.c_compilation_failed}\n${err.msg()}')
			exit(1)
		}
	}
}

fn run_jit(input w.Input, config VMConfig) ! {
	code.run_jit(
		input:                input
		defines:              config.defines
		parallel:             !config.no_parallel
		prod:                 config.prod
		comptime_backend:     config.comptime_backend
		has_comptime_backend: config.has_comptime_backend
		is_colored:           term.can_show_color_on_stderr()
		allocator:            config.allocator
	)!
}

fn compile_wasm(input w.Input, config VMConfig) ![]u8 {
	return code.compile_wasm(
		input:                input
		defines:              config.defines
		parallel:             !config.no_parallel
		prod:                 config.prod
		comptime_backend:     config.comptime_backend
		has_comptime_backend: config.has_comptime_backend
		is_colored:           term.can_show_color_on_stderr()
		allocator:            config.allocator
	)
}

fn run_wasm(input w.Input, arg0 string, args []string, config VMConfig) ! {
	al := config.allocator
	path := os.join_path(os.w_tmp_dir(al), 'w_wasm_${os.getpid()}.wasm'@(al), al)
	os.write_file_array(path, compile_wasm(input, config)!, al)!
	status := run_wasm_file(path, arg0, args, al) or {
		os.rm(path, al) or {}
		return err
	}
	os.rm(path, al) or {}
	exit(status)
}

fn run_wasm_file(path string, arg0 string, args []string, al mem.Allocator) !int {
	node := os.find_abs_path_of_executable('node', al) or {
		return error('running a `wasm` module needs `node` in `PATH`'@error)
	}
	script := 'const{WASI}=require("node:wasi");const w=new WASI({version:"preview1",args:process.argv.slice(2),env:process.env,returnOnExit:true});WebAssembly.instantiate(require("fs").readFileSync(process.argv[1]),w.getImportObject()).then(r=>{process.exitCode=w.start(r.instance)}).catch(e=>{console.error(e.message);process.exitCode=1})'
	command := [
		os.quoted_path(node, al),
		'--no-warnings',
		'--stack-size=8192',
		'-e',
		os.quoted_path(script, al),
		os.quoted_path(path, al),
		os.quoted_path(arg0, al),
	]
	for a in args {
		command << os.quoted_path(a, al)
	}
	return os.system(command.join(' ', al), al)
}

fn run(input w.Input, config VMConfig) ! {
	al := config.allocator
	i := code.interpret(
		input:                input
		defines:              config.defines
		parallel:             !config.no_parallel
		prod:                 config.prod
		comptime_backend:     config.comptime_backend
		has_comptime_backend: config.has_comptime_backend
		is_colored:           term.can_show_color_on_stderr()
		vm_config:            vm.Config{
			enable_backtrace: config.backtrace
			allocator:        al
		}
		allocator:            al
	)!
	if i.vm.errors.len > 0 {
		w_errors := ''
		for werr in i.vm.errors {
			pretty :: errors.pretty(i.facts, werr, term.can_show_color_on_stderr(), al)
			w_errors = '${w_errors}${pretty}\n'@(al)
		}
		return error(w_errors)
	} else if config.dump {
		eprintln('[${i.result}] ${i.vm.format_value(i.vm.stack_last_popped())}')
	}
	i.shutdown()
}

// build_c transpiles `input` to C99 and compiles it and returns the path to the compiled binary.
fn build_c(input w.Input, config CConfig) !string {
	al := config.allocator
	match config.runtime_backend {
		.c {}
		.vm, .jit, .wasm {
			return error('unsupported target backend "${config.runtime_backend}" (only `.c` is supported here)'@error)
		}
	}
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	aal := arena.allocator()
	defs := config.defines.clone(aal)
	if config.bake_args {
		prog_name :: if input.type == .file { input.source } else { exe.name(aal) }
		arg_list := []string{@allocator: aal}
		arg_list << prog_name
		for a in config.program_args {
			arg_list << a
		}
		defs[w.c_program_args_define] = arg_list.join('\n', aal)
	} else {
		defs.delete(w.c_program_args_define)
	}
	res := code.transpile_c(
		input:                input
		defines:              defs
		parallel:             !config.no_parallel
		prod:                 config.prod
		cc:                   config.cc
		cc_flags:             config.flags
		comptime_backend:     config.comptime_backend
		has_comptime_backend: config.has_comptime_backend
		is_colored:           term.can_show_color_on_stderr()
		vm_config:            vm.Config{
			enable_backtrace: config.backtrace
		}
		allocator:            al
	)!
	defer {
		res.free(al)
	}
	base :: if input.type == .file {
		os.file_name(input.source, aal).all_before_last('.', aal)
	} else {
		'w_program'
	}
	flags := config.flags
	is_emscripten_page :: (config.defines[w.c_target_os_define] or { '' }) == w.c_os_wasm32_emcc && config.output.ends_with('.html')
	if is_emscripten_page {
		shell_file :: emscripten_shell_file(input, &config.flags, aal)
		if shell_file != '' {
			flags = config.flags.clone(aal)
			flags.add_args(['--shell-file', shell_file], .link, aal)
		}
	}
	return cgen.build(res,
		base:      base
		cc:        config.cc
		flags:     flags
		show_cc:   config.show_cc
		prod:      config.prod
		target_os: config.defines[w.c_target_os_define] or { '' }
		lib_name:  config.lib_name
		output:    config.output
		allocator: al
	)
}

// emscripten_shell_file returns the page template of an `.html` Emscripten build of `input`, the
// `platforms/emscripten/shell.html` of the project or of W, or `''` if `flags` has a `--shell-file`.
fn emscripten_shell_file(input w.Input, flags &cc.Flags, al mem.Allocator) string {
	for arg in flags.ldflags {
		if arg == '--shell-file' || arg.starts_with('--shell-file=') {
			return ''
		}
	}
	if input.type == .file {
		input_dir :: if os.is_dir(input.source, al) { input.source } else { os.dir(input.source, al) }
		project_shell :: os.join_path(input_dir, 'platforms', 'emscripten', 'shell.html', al)
		if os.is_file(project_shell, al) {
			return project_shell
		}
	}
	w_root :: exe.root(allocator: al) or { return '' }
	return os.join_path(w_root, 'platforms', 'emscripten', 'shell.html', al)
}

// run_c builds `input` to a C binary and runs it and exits with the exit code from the run program.
fn run_c(input w.Input, config CConfig) ! {
	al := config.allocator
	bin_path := build_c(input, config)!
	run_argv := []string{@allocator: al}
	run_argv << bin_path
	for a in config.program_args {
		run_argv << a
	}
	cmd := run_argv.join(' ', al)
	code_ret := os.system(cmd, al)
	os.rm(bin_path, al) or { // the pid named binary is this run's only
	}
	al.free(cmd.str)
	run_argv.free()
	al.free(bin_path.str)
	if code_ret != 0 {
		exit(code_ret)
	}
}

@[params]
struct OutputConfig {
	out                  string
	backend              w.Backend
	is_run               bool
	program_args         []string
	defines              #[string]string
	dump                 bool
	backtrace            bool
	no_parallel          bool
	cc                   string
	flags                cc.Flags // `-cflags` and `-ldflags`
	show_cc              bool
	prod                 bool
	comptime_backend     w.Backend
	has_comptime_backend bool
	allocator            mem.Allocator
}

// build_to_output builds `input` to the path given via `-o`/`-output`.
fn build_to_output(input w.Input, config OutputConfig) ! {
	al := config.allocator
	out := config.out
	if os.is_dir(out, al) || out.ends_with(os.c_path_separator) {
		if !os.is_dir(out, al) {
			return error('output directory "${out}" does not exist'@error)
		}
		base := if input.type == .file {
			os.file_name(input.source, al).all_before_last('.', al)
		} else {
			'w_program'
		}
		out = os.join_path(out.trim_string_right(os.c_path_separator, al), base, al)
	}
	if out.ends_with('.wasm') {
		vm_config := VMConfig{
			no_parallel:          config.no_parallel
			defines:              config.defines
			prod:                 config.prod
			comptime_backend:     config.comptime_backend
			has_comptime_backend: config.has_comptime_backend
			allocator:            al
		}
		os.write_file_array(out, compile_wasm(input, vm_config)!, al)!
		if config.is_run {
			arg0 := if input.type == .file { input.source } else { exe.name(al) }
			exit(run_wasm_file(out, arg0, config.program_args, al)!)
		}
		return
	}
	if out.ends_with('.c') {
		if config.is_run {
			return error('cannot `run` a C source output (-o ${out})'@error)
		}
		// `source_arena` allocates what is only needed to write the C source
		source_arena := mem.make_arena(grow: true)
		defer {
			source_arena.free()
		}
		source_allocator := source_arena.allocator()
		c_defines := config.defines.clone(source_allocator)
		c_defines.delete(w.c_program_args_define)
		res := code.transpile_c(
			input:                input
			defines:              c_defines
			parallel:             !config.no_parallel
			prod:                 config.prod
			cc:                   config.cc
			cc_flags:             config.flags
			comptime_backend:     config.comptime_backend
			has_comptime_backend: config.has_comptime_backend
			is_colored:           term.can_show_color_on_stderr()
			vm_config:            vm.Config{
				enable_backtrace: config.backtrace
			}
			allocator:            al
		)!
		defer {
			res.free(al)
		}
		os.write_file(out, res.source, al)!
		flags := res.cc_flags(&config.flags, config.defines[w.c_target_os_define] or { '' }, source_allocator)
		if flags.len > 0 {
			message.eprintln(.notice, 'compiling ${out} needs: ${flags.join(' ', source_allocator)}'@(source_allocator))
		}
		return
	}
	// `-o` decides output implicitly from extensions `.c` (above) is C source, `.wbc` is bytecode, all other is a native executable
	if config.backend == .c || !out.ends_with('.wbc') {
		lib_name := if w.c_shared_define in config.defines { os.file_name(out, al) } else { '' }
		defer {
			if lib_name != '' {
				al.free(lib_name.str)
			}
		}
		bin_path := build_c(input,
			runtime_backend:      .c
			program_args:         config.program_args
			defines:              config.defines
			backtrace:            config.backtrace
			no_parallel:          config.no_parallel
			cc:                   config.cc
			flags:                config.flags
			show_cc:              config.show_cc
			prod:                 config.prod
			comptime_backend:     config.comptime_backend
			has_comptime_backend: config.has_comptime_backend
			bake_args:            false
			lib_name:             lib_name
			output:               out
			allocator:            al
		)!
		defer {
			al.free(bin_path.str)
		}
		if config.is_run {
			run_argv := []string{@allocator: al}
			run_argv << bin_path
			for a in config.program_args {
				run_argv << a
			}
			cmd := run_argv.join(' ', al)
			code_ret := os.system(cmd, al)
			al.free(cmd.str)
			run_argv.free()
			if code_ret != 0 {
				exit(code_ret)
			}
		}
		return
	}
	// `.wbc`
	bc_path := out
	save_bc(input, bc_path,
		dump:                 config.dump
		backtrace:            config.backtrace
		no_parallel:          config.no_parallel
		defines:              config.defines
		prod:                 config.prod
		comptime_backend:     config.comptime_backend
		has_comptime_backend: config.has_comptime_backend
		allocator:            al
	)!
	if config.is_run {
		load_bc(bc_path,
			dump:        config.dump
			backtrace:   config.backtrace
			no_parallel: config.no_parallel
			defines:     config.defines
			allocator:   al
		)!
	}
}

// open_out opens a *writable* / output `Stream` from `uri` and returns it on success, errors otherwise.
//
// Accepted `uri`s:
//  `-`             - stdout
//  anything else   - file path
//
// TODO: Add TCP and unix sockets support here someday :)
fn open_out(uri string, al mem.Allocator) !&iostream.IOStream {
	if uri == '-' {
		return iostream.new_from_stdout(al)
	}
	return iostream.open_file_write(uri, al)
}

// open_in opens a *readable* / input `Stream` from `uri` and returns it on success, errors otherwise.
// See also: open_out
fn open_in(uri string, al mem.Allocator) !&iostream.IOStream {
	if uri == '-' {
		return iostream.new_from_stdin(al)
	}
	return iostream.open_file_read(uri, al)
}

// save_bc compiles the input and writes the .wbc bytes to the output stream at `out_uri`.
fn save_bc(input w.Input, out_uri string, config VMConfig) ! {
	al := config.allocator
	outs := open_out(out_uri, al)!
	defer {
		outs.close()
	}
	cfg := code.Config{
		input:                input
		defines:              config.defines
		parallel:             !config.no_parallel
		prod:                 config.prod
		comptime_backend:     config.comptime_backend
		has_comptime_backend: config.has_comptime_backend
		is_colored:           term.can_show_color_on_stderr()
		vm_config:            vm.Config{
			enable_backtrace: config.backtrace
		}
		allocator:            al
	}
	code.save_to_stream(cfg, outs)!
}

// load_bc reads a .wbc byte stream from `in_uri` and runs it.
fn load_bc(in_uri string, config VMConfig) ! {
	al := config.allocator
	src := open_in(in_uri, al)!
	defer {
		src.close()
	}
	ran := code.run_from_stream(src, vm.Config{
		enable_backtrace: config.backtrace
		allocator:        al
	})!
	defer {
		ran.loaded.shutdown()
	}
	v := &ran.loaded.vm
	if v.errors.len > 0 {
		emsg := ''
		for e in v.errors {
			emsg = '${emsg}${e.text}\n'@(al)
		}
		return error(emsg)
	}
	if config.dump {
		eprintln('[${ran.result}] ${v.format_value(v.stack_last_popped())}')
	}
}

fn run_repl(opt Options, al mem.Allocator) ! {
	defines :: parse_defines(opt.define, al)
	rl := readline.Readline{
		allocator: al
	}
	source := []string{@allocator: al}
	for file_to_load in opt.load {
		if !os.is_file(file_to_load, al) {
			return error('expected "${file_to_load}" to be a file'@error)
		}
		source_code := os.read_file(file_to_load, al) or {
			return error('failed to load file "${file_to_load}": ${err.msg()}'@error)
		}
		source << '// contents of file "${file_to_load}" follows:'@(al)
		for l in source_code.split_into_lines(al) {
			source << l
		}
		source << '// end of file "${file_to_load}"'@(al)
		if opt.dump {
			eprintln('loaded file "${file_to_load}"')
		}
	}
	for i := source.len - 1; i >= 0; i-- {
		rl.previous_lines << source[i].runes(al)
	}
	for {
		line := rl.read_line('>>> ') or { break }
		lines :: '${source.join('\n', al)}\n${line}'@(al)
		w_in := w.Input{
			source: lines
			type:   .code
		}
		run(w_in,
			dump:        opt.dump
			backtrace:   opt.backtrace
			no_parallel: opt.no_parallel
			prod:        opt.prod
			defines:     defines
			allocator:   al
		) or {
			eprintln('${w.c_compilation_failed}\n${err.msg()}')
			continue
		}
		source << line.trim_space(al)
	}
}

// run_doctor_sub_command prints `wlang doctor [-json] [-strict]`, information useful for bug reports.
fn run_doctor_sub_command(args []string, al mem.Allocator) ! {
	for arg in args {
		if arg !in ['-json', '-strict'] {
			return error('unknown argument `${arg}`. Usage: ${exe.name(al)} doctor [-json] [-strict]'@error)
		}
	}
	r := doctor_report(al)
	if '-json' in args {
		print(r.to_json(al))
	} else {
		print(r.text(al))
	}
	if '-strict' in args && r.has_errors() {
		return error('`doctor` found errors')
	}
}

// doctor_report returns information about `wlang` and the tools it uses.
fn doctor_report(al mem.Allocator) doctor.Report {
	r := doctor.Report{}
	r.section(exe.name(al))
	r.add('Version', version_info, doctor.Item{})
	wlang_exe := exe.w(allocator: al) or { '' }
	r.add('Path', '"${wlang_exe}"'@(al), doctor.Item{
		status: if wlang_exe == '' { .error } else { .ok }
	})
	root := exe.root(allocator: al) or { '' }
	r.add('Root', '"${root}"'@(al), doctor.Item{})
	modules_dir := os.join_path(root, 'modules', al)
	has_modules := os.is_dir(modules_dir, al)
	r.add('Modules', '"${modules_dir}"'@(al), doctor.Item{
		status: if has_modules { .ok } else { .error }
		remedy: if has_modules { '' } else { 'the W modules are missing, reinstall W or set `W_ROOT`' }
	})
	r.add('Host', '${os.user_os()} ${doctor.host_arch()}'@(al), doctor.Item{})

	r.section('C compilers')
	add_default_cc(&r, 'Default', .any, al)
	add_default_cc(&r, 'Default -prod', .prod, al)
	for name in ['tcc', 'gcc', 'clang', 'cc'] {
		path := os.find_abs_path_of_executable(name, al) or {
			r.add(name, 'not found', doctor.Item{})
			continue
		}
		r.add(name, '"${path}" ${cc.compiler_version(path, al)}'@(al), doctor.Item{})
	}

	r.section('Tools')
	git := os.find_abs_path_of_executable('git', al) or { '' }
	r.add('git', if git == '' { 'not found' } else { '"${git}"'@(al) }, doctor.Item{
		status: if git == '' { .notice } else { .ok }
		remedy: if git == '' { 'needed for the commit in the version' } else { '' }
	})

	r.section('env')
	// `W_EXE` and `W_ROOT` are set by `wlang` itself
	for name in ['W_FLAGS', 'W_TMP'] {
		value := os.getenv(name, al) or { continue }
		r.add(name, value, doctor.Item{})
	}
	return r
}

// add_default_cc adds the C compiler `wlang` uses for `kind` builds to `r`.
fn add_default_cc(r &doctor.Report, key string, kind cc.CCKind, al mem.Allocator) {
	argv := cc.cc_command('', kind, al) or {
		r.add(key, 'not found', doctor.Item{
			status: .error
			remedy: 'install `gcc`, `clang` or `tcc`, or select a C compiler with `-cc`'
		})
		return
	}
	r.add(key, '"${argv[0]}"'@(al), doctor.Item{})
}

// run_fmt_sub_command runs `wlang fmt [-w | -verify] <file.w | dir | . | ..> ...`.
fn run_fmt_sub_command(args []string, al mem.Allocator) ! {
	in_place := false
	is_verify := false // exit(1) if input(s) is not formatted
	paths := []string{@allocator: al}
	defer {
		paths.free()
	}
	for arg in args {
		if arg == '-w' {
			in_place = true
		} else if arg == '-verify' {
			is_verify = true
		} else if arg == '-h' || arg == '-help' {
			println('Usage: ${exe.name(al)} fmt [-w | -verify] <file.w | dir | . | ..> ...'@(al))
			return
		} else {
			paths << arg
		}
	}
	if paths.len == 0 {
		return error('no input paths given. Usage: ${exe.name(al)} fmt [-w | -verify] <file.w | dir | . | ..> ...')
	}
	files := []string{@allocator: al}
	defer {
		for file in files {
			al.free(file.str)
		}
		files.free()
	}
	for path in paths {
		if os.is_dir(path, al) {
			found := os.walk_ext(path, '.w', allocator: al)
			for f in found {
				files << f
			}
			found.free()
		} else if os.is_file(path, al) {
			files << path.clone(al)
		} else {
			return error('"${path}" is not a file or directory'@error)
		}
	}
	if files.len == 0 {
		return error('no `.w` files found in the given path(s)')
	}
	not_formatted := 0
	for file in files {
		is_formatted := fmt_file(file, in_place: in_place, is_verify: is_verify, allocator: al)!
		if !is_formatted {
			not_formatted++
		}
	}
	if not_formatted > 0 {
		exit(1)
	}
}

@[params]
struct FmtConfig {
	in_place  bool // write the formatted source back to the file
	is_verify bool // only check that the file is formatted
	allocator mem.Allocator
}

// fmt_file formats `file`.
fn fmt_file(file string, config FmtConfig) !bool {
	al := config.allocator
	formatted := format_w_file(file, al)!
	defer {
		al.free(formatted.str)
	}
	if config.is_verify {
		current := os.read_file(file, al)!
		defer {
			al.free(current.str)
		}
		if formatted != current {
			print(file)
			println(' is not formatted')
			return false
		}
	} else if config.in_place {
		write_formatted(file, formatted, al)!
		eprint('formatted ')
		eprintln(file)
	} else {
		print(formatted)
	}
	return true
}

// format_w_file lexes and parses `path` in formatter mode and returns the formatted source.
fn format_w_file(path string, al mem.Allocator) !string {
	input := w.Input{
		source: path
		type:   .file
	}
	input_u8 := input.to(.buffer_u8, al)!
	defer {
		input_u8.free()
	}
	if ast.is_wfmt_off(input_u8.buffer_u8) {
		return input_u8.buffer_u8.bytestr(al)
	}

	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	f := facts.new_facts(ts, al)
	defer {
		f.free()
		ts.free()
		code_ast.free()
	}
	input_id := f.register_input(input)
	l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, keep_ignored: true, allocator: al)
	tokens := l.lex_all()
	defer {
		token.free_lexemes(tokens, input_u8.buffer_u8, al)
		tokens.free()
		l.free()
	}
	if l.errors.len > 0 {
		return error(errors_text(f, l.errors, al))
	}

	p := parser.make(
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		mode:      .fmt
		allocator: al
	)
	defer {
		p.free()
	}
	p.parse()
	if p.errors.len > 0 {
		return error(errors_text(f, p.errors, al))
	}

	formatted := ast.format(code_ast, ts, input_u8.buffer_u8, al)
	defer {
		al.free(formatted.str)
	}
	return '${formatted}\n'@(al)
}

// errors_text returns `werrors` pretty printed.
fn errors_text(f &facts.Facts, werrors []w.WError, al mem.Allocator) string {
	sb := strings.new_builder(256, al)
	defer {
		sb.free()
	}
	for i, werr in werrors {
		if i > 0 {
			sb.write_u8(`\n`)
		}
		text := errors.pretty(f, werr, term.can_show_color_on_stderr(), al)
		sb.write_string(text)
		al.free(text.str)
	}
	return sb.clone(al)
}

// write_formatted writes `formatted_w_code` to `file` (keeps a temporary `<file>.bak`).
fn write_formatted(file string, formatted_w_code string, al mem.Allocator) ! {
	tmp := '${file}.tmp'@(al)
	defer {
		al.free(tmp.str)
	}

	os.cp(file, tmp, allocator: al)!
	os.write_file(tmp, formatted_w_code, al)!
	w_bak_file_dir := wfmt_backup_dir(al)
	defer {
		al.free(w_bak_file_dir.str)
	}
	os.mkdir_all(w_bak_file_dir, allocator: al)!
	file_name := os.base(file, al)
	bak_name := '${file_name}.${time.now().unix()}.bak'@(al)
	w_bak_file := os.join_path(w_bak_file_dir, bak_name, al)
	al.free(bak_name.str)
	al.free(file_name.str)
	defer {
		al.free(w_bak_file.str)
	}
	os.cp(file, w_bak_file, allocator: al) or {
		os.rm(tmp, al) or {}
		return error('failed copying "${file}" to "${w_bak_file}": ${err.msg()}'@error)
	}

	// NOTE: move via copy instead of mv/rename, so it works across devices/partitions
	os.mv_by_cp(tmp, file, allocator: al) or { return error('failed moving "${tmp}" to "${file}": ${err.msg()}'@error) }
}

fn wfmt_backup_dir(al mem.Allocator) string {
	now := time.now().format_rfc3339(al)
	no_colons := now.replace(':', '', al)
	ts := no_colons.replace('.', '_', al)
	w_tmp := os.w_tmp_dir(al)
	dir := os.join_path(w_tmp, 'wfmt', ts, al)
	al.free(w_tmp.str)
	al.free(ts.str)
	al.free(no_colons.str)
	al.free(now.str)
	return dir
}
