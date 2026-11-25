// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
$import mem
$import os
$import w
$import w.vm
$import w.code
$import w.errors
$import w.iostream
$import w.cc
$import w.cgen
$import w.target
$import w.cli
$import w.dotw
$import w.exe
$import readline
$import term
$import term.message
$import time
$import w.ast
$import w.lexer
$import w.parser
$import w.facts
$import w.types

version :: '0.1.0'
version_info :: $run w_version_string()
exit_code_cli_usage_error :: 64 // "Command-line usage error"
c_default_backend :: w.Backend.c // backend used if `-b` is not passed explicitly

fn w_version_string() string {
	os.find_abs_path_of_executable('git') or { return 'wlang v${version}' }
	res := os.execute('git -C "${@code.dir}" rev-parse --short HEAD')
	if res.exit_code != 0 {
		panic('`git rev-parse --short HEAD` failed with exit code ${res.exit_code}: ${res.output}')
	}
	return 'wlang v${version} ${res.output.trim_space()}'
}

c_sub_commands :: w_sub_commands() // TODO: currently cleaned up by OS we need a strategy for these...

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

c_flags :: [23]cli.Flag{
	cli.Flag{name: 'help', short: 'h', kind: .toggle, help: 'show this help'},
	cli.Flag{name: 'version', short: 'v', kind: .toggle, help: 'show the version'},
	cli.Flag{name: 'interpret', short: 'e', kind: .toggle, help: 'the input is W code, not a file'},
	cli.Flag{name: 'backend', short: 'b', kind: .value, help: '`vm`, `c`, `jit` or `wasm` (`wasm`/`vm` implicit via `-o x.wasm`/`-o x.wbc`)'},
	cli.Flag{name: 'output', short: 'o', kind: .value, help: 'write an executable, C source (`.c`) or bytecode (`.wbc`) to the path'},
	cli.Flag{name: 'define', short: 'd', kind: .list, help: 'compile time define `name` or `name=value`'},
	cli.Flag{name: 'load', short: 'l', kind: .list, help: 'load a file into the REPL'},
	cli.Flag{name: 'cc', short: '', kind: .value, help: 'C compiler of the C backend, e.g. `gcc` or `"zig cc"`'},
	cli.Flag{name: 'cflags', short: '', kind: .list, help: 'C compiler flags'},
	cli.Flag{name: 'ldflags', short: '', kind: .list, help: 'linker flags'},
	cli.Flag{name: 'show-cc', short: '', kind: .toggle, help: 'print the C compiler commands'},
	cli.Flag{name: 'os', short: '', kind: .value, help: 'target OS of a `-o` build (defines `@os.<os>`)'},
	cli.Flag{name: 'arch', short: '', kind: .value, help: 'target architecture of a `-o` build (defines `@arch.<arch>`)'},
	cli.Flag{name: 'comptime-backend', short: '', kind: .value, help: 'backend running `\$run` code, `vm`, `c` or `jit`'},
	cli.Flag{name: 'prod', short: '', kind: .toggle, help: 'optimized build without asserts'},
	cli.Flag{name: 'backtrace', short: '', kind: .toggle, help: 'print a backtrace on panics and failed asserts'},
	cli.Flag{name: 'shared', short: '', kind: .toggle, help: 'build a shared library with `-o`, no C `main` (see `__w_init`/`__w_main`)'},
	cli.Flag{name: 'no-bounds-checking', short: '', kind: .toggle, help: 'build without array, fixed array and other bounds checks'},
	cli.Flag{name: 'dump', short: '', kind: .toggle, help: 'dump the compiled bytecode'},
	cli.Flag{name: 'no-parallel', short: '', kind: .toggle, help: 'disable runtime parallel logic'},
	cli.Flag{name: 'save-bc', short: '', kind: .value, help: 'save the compiled bytecode to the path'},
	cli.Flag{name: 'load-bc', short: '', kind: .value, help: 'run bytecode saved with `-save-bc`'},
	cli.Flag{name: 'no-dot-w', short: '', kind: .toggle, help: 'disable all `.w` file processing'},
}

// set sets option of the flag named `name` (a `c_flags` name) to `value`.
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

// flag_table returns `c_flags` as an array for `cli`.
fn flag_table(al mem.Allocator) []cli.Flag {
	out := []cli.Flag{cap: c_flags.len, @allocator: al}
	for f in c_flags {
		out << f
	}
	return out
}

fn w_sub_commands(alloc mem.Allocator) []string {
	a :: __pick_allocator(alloc, context.@allocator)
	sub_commands := []string{@allocator: a}
	sub_commands << 'run'
	sub_commands << 'test'
	sub_commands << 'fmt'
	sub_commands << 'self'
	return sub_commands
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
	p :: cli.parse(all, flag_table(al), sub_commands: c_sub_commands, program: exe.name(al), allocator: al)!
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
	if cl.opts.no_dot_w || cl.opts.interpret || cl.sub_command in ['fmt', 'test', 'self'] || '-no-dot-w' in cl.rest {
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
fn with_dot_w(path string, prod bool, args []string, al mem.Allocator) !CLI {
	dot_w_file := dotw.load(path, al)!
	flags := dot_w_file.flags(prod, al)
	dot_w_file.free()
	p := cli.parse(flags, flag_table(al), program: exe.name(al), allocator: al) or {
		return error('dot w file ${path}: ${err.msg()}'@error)
	}
	if p.rest.len > 0 {
		return error('dot w file ${path}: `${p.rest[0]}` is not a flag'@error)
	}
	c := parse_cli(args, flags, al)!
	if c.opts.prod != prod {
		return with_dot_w(path, c.opts.prod, args, al)
	}
	return c
}

// usage returns the `wlang -h` text.
fn usage(al mem.Allocator) string {
	exe_name :: exe.name(al)
	return cli.usage('Usage: ${exe_name} [flags] run <file.w> [program arguments]
       ${exe_name} [flags] -o <output> <file.w>
       ${exe_name} [flags] -e <code> [program arguments]
       ${exe_name} [flags] test [test runner flags] <dirs or files>
       ${exe_name} fmt [-w | -verify] <file.w | dir> ...
       ${exe_name} [flags] self  (rebuild `${exe_name}` itself from `wlang.w`)
       ${exe_name} [flags]  (REPL)

Flags (also read from `W_FLAGS`, a repeated flag takes the last value):', flag_table(al), al)
}

// run_test_sub_command runs `cmd/wtest` (building it first if needed) with the arguments after `test`.
fn run_test_sub_command(cl &CLI, al mem.Allocator) ! {
	wlang := exe.w(allocator: al)!

	root := exe.root(allocator: al) or { os.getwd(al) }
	cmd_dirs :: [os.dir(wlang, al), os.join_path(os.getwd(al), 'cmd', al), os.join_path(root, 'cmd', al)]
	cmd_dir := ''
	for d in cmd_dirs {
		if os.is_file(os.join_path(d, 'wtest.w', al), al) {
			cmd_dir = d
			break
		}
	}
	if cmd_dir == '' {
		return error('`wtest.w` not found beside `${exe.name(al)}`, in `./cmd` or in `${root}/cmd`'@error)
	}
	wtest_src := os.join_path(cmd_dir, 'wtest.w', al)
	wtest := os.join_path(cmd_dir, 'wtest', al)
	sources := os.walk_ext(os.join_path(cmd_dir, '..', 'modules', 'w', 'test', al), '.w', allocator: al)
	sources << wlang
	sources << wtest_src
	wtest_mod :: if os.exists(wtest, al) { os.file_last_mod_unix(wtest, al) } else { i64(0) }
	outdated := false
	for src in sources {
		if os.file_last_mod_unix(src, al) > wtest_mod {
			outdated = true
		}
	}
	if outdated {
		// `cmd/wtest` is built with the C compiler the tests use
		build := []string{@allocator: al}
		build << wlang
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

fn self_source(wlang string, al mem.Allocator) !string {
	src := os.join_path(os.dir(wlang, al), 'wlang.w', al)
	if !os.is_file(src, al) {
		return error('`${exe.name(al)} self`: `${src}` not found beside `${wlang}`'@error)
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
	// `wlang` is *the* W executable. Setting it here allows for child processes to locate it via `W_EXE`
	// TODO: this is not as straightforward as first thought. Maybe `exe.w` should be different?
	exe.w(setenv: true, allocator: al) or { panic(err.msg()) }
	exe.root(setenv: true, allocator: al) or { '' }

	args := arguments(al)
	cl := parse_cli(args.slice_view(1, args.len), []string{}, al) or {
		eprintln(err.msg())
		exit(exit_code_cli_usage_error)
		return
	}

	// Locate any `.w` files next to the input
	dot_w := find_dot_w(&cl, al)
	if dot_w != '' {
		cl = with_dot_w(dot_w, cl.opts.prod, args.slice_view(1, args.len), al) or {
			eprintln(err.msg())
			exit(exit_code_cli_usage_error)
			return
		}
	}
	opt := cl.opts
	if opt.version {
		println(version_info)
		exit(0)
	}
	if opt.help {
		println(usage(al))
		exit(0)
	}
	if dot_w != '' {
		// NOTE: `.w` files ares hidden so if one is used it should ALWAYS notify users somehow
		message.eprintln(.note, 'using dot w file ${dot_w}\n      flags: ${cl.dot_w_flags.join(' ', al)}'@(al))
	}
	if cl.sub_command == 'fmt' {
		run_fmt_sub_command(cl.rest, al) or {
			eprintln('fmt failed:\n${err.msg()}')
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
		self_target = exe.w(allocator: al) or {
			eprintln(err.msg())
			exit(1)
			return
		}
		src :: self_source(self_target, al) or {
			eprintln(err.msg())
			exit(1)
			return
		}
		opt.paths = [src]
		exe_ext :: $if @os.windows { '.exe' } $else { '' }
		opt.output = os.join_path(os.w_tmp_dir(al), 'wlang_self_${os.getpid()}${exe_ext}'@(al), al)
	}
	if opt.save_bc != '' && opt.load_bc != '' {
		eprintln('-save-bc and -load-bc are mutually exclusive')
		exit(exit_code_cli_usage_error)
	}
	if opt.output != '' && (opt.save_bc != '' || opt.load_bc != '') {
		eprintln('-o/-output can not be combined with -save-bc or -load-bc')
		exit(exit_code_cli_usage_error)
	}
	defines := parse_defines(opt.define, al)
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
		names := []string{cap: cgen.target_oses.len, @allocator: al}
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
		arch_names := []string{cap: target.arches.len, @allocator: al}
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
	program_args := []string{@allocator: al}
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
		program_args = cl.rest.slice_clone(1, cl.rest.len, al)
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
		program_args = opt.paths.slice_clone(1, opt.paths.len, al)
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
	if !opt.interpret && os.is_file(file_path_or_code, al) {
		arg_list := [file_path_or_code]
		for a in program_args {
			arg_list << a
		}
		defines['__w_args'] = arg_list.join('\n', al)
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
				replace_file(opt.output, self_target, al) or {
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
		arg_list := [exe.name(al)]
		for a in program_args {
			arg_list << a
		}
		defines['__w_args'] = arg_list.join('\n', al)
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
				run_wasm(w_in, exe.name(al), program_args,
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
	cmd := [
		os.quoted_path(node, al),
		'--no-warnings',
		'--stack-size=8192',
		'-e',
		os.quoted_path(script, al),
		os.quoted_path(path, al),
		os.quoted_path(arg0, al),
	]
	for a in args {
		cmd << os.quoted_path(a, al)
	}
	return os.system(cmd.join(' ', al), al)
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
	defs := config.defines.clone(al)
	if config.bake_args {
		prog_name :: if input.type == .file { input.source } else { exe.name(al) }
		arg_list := [prog_name]
		for a in config.program_args {
			arg_list << a
		}
		defs['__w_args'] = arg_list.join('\n', al)
	} else {
		defs.delete('__w_args')
	}
	res := code.transpile_c(
		input:                input
		defines:              defs
		parallel:             !config.no_parallel
		prod:                 config.prod
		cc:                   config.cc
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
		os.file_name(input.source, al).all_before_last('.', al)
	} else {
		'w_program'
	}
	return cgen.build(res,
		base:      base
		cc:        config.cc
		flags:     config.flags
		show_cc:   config.show_cc
		prod:      config.prod
		target_os: config.defines[w.c_target_os_define] or { '' }
		lib_name:  config.lib_name
		allocator: al
	)
}

// run_c builds `input` to a C binary and runs it and exits with the exit code from the run program.
fn run_c(input w.Input, config CConfig) ! {
	al := config.allocator
	bin_path := build_c(input, config)!
	run_argv := [bin_path]
	for a in config.program_args {
		run_argv << a
	}
	code_ret := os.system(run_argv.join(' ', al), al)
	os.rm(bin_path, al) or { // the pid named binary is this run's only
	}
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
		c_defines := config.defines.clone(al)
		c_defines.delete('__w_args')
		res := code.transpile_c(
			input:                input
			defines:              c_defines
			parallel:             !config.no_parallel
			prod:                 config.prod
			cc:                   config.cc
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
		flags := res.cc_flags(&config.flags, config.defines[w.c_target_os_define] or { '' }, al)
		if flags.len > 0 {
			message.eprintln(.note, 'compiling ${out} needs: ${flags.join(' ', al)}'@(al))
		}
		return
	}
	// `-o` decides output implicitly from extensions `.c` (above) is C source, `.wbc` is bytecode, all other is a native executable
	if config.backend == .c || !out.ends_with('.wbc') {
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
			lib_name:             if w.c_shared_define in config.defines { os.file_name(out, al) } else { '' }
			allocator:            al
		)!
		os.mv(bin_path, out, al) or {
			os.cp(bin_path, out, allocator: al)!
			os.rm(bin_path, al) or {}
		}
		if config.is_run {
			run_argv := [os.real_path(out, al)]
			for a in config.program_args {
				run_argv << a
			}
			code_ret := os.system(run_argv.join(' ', al), al)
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

// run_fmt_sub_command runs `wlang fmt [-w | -verify] <file.w | dir | . | ..> ...`.
fn run_fmt_sub_command(args []string, al mem.Allocator) ! {
	in_place := false
	is_verify := false // exit(1) if input(s) is not formatted
	paths := []string{@allocator: al}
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
	for path in paths {
		if os.is_dir(path, al) {
			for f in os.walk_ext(path, '.w', allocator: al) {
				files << f
			}
		} else if os.is_file(path, al) {
			files << path
		} else {
			return error('"${path}" is not a file or directory'@error)
		}
	}
	if files.len == 0 {
		return error('no `.w` files found in the given path(s)')
	}
	not_formatted := 0
	for file in files {
		formatted := format_w_file(file, al)!
		if is_verify {
			if formatted != os.read_file(file, al)! {
				println('${file} is not formatted')
				not_formatted++
			}
		} else if in_place {
			write_formatted(file, formatted, al)!
			eprintln('formatted ${file}')
		} else {
			print(formatted)
		}
	}
	if not_formatted > 0 {
		exit(1)
	}
}

// format_w_file lexes and parses `path` in formatter mode and returns its formatted source.
fn format_w_file(path string, al mem.Allocator) !string {
	code_ast := ast.new_ast(al)
	ts := types.new_types(al)
	f := facts.new_facts(ts, al)
	input := w.Input{
		source: path
		type:   .file
	}
	input_id := f.register_input(input)
	input_u8 := input.to(.buffer_u8, al)!
	if ast.is_wfmt_off(input_u8.buffer_u8) {
		return input_u8.buffer_u8.bytestr(al)
	}

	l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8, keep_ignored: true, allocator: al)
	tokens :: l.lex_all()
	if l.errors.len > 0 {
		w_errors := ''
		for werr in l.errors {
			w_errors = '${w_errors}${errors.pretty(f, werr, term.can_show_color_on_stderr(), al)}\n'@(al)
		}
		return error(w_errors.trim('\n', al))
	}

	p := parser.make(
		tokens:    tokens
		code_ast:  code_ast
		types_reg: ts
		facts:     f
		mode:      .fmt
		allocator: al
	)
	p.parse()
	if p.errors.len > 0 {
		w_errors := ''
		for werr in p.errors {
			w_errors = '${w_errors}${errors.pretty(f, werr, term.can_show_color_on_stderr(), al)}\n'@(al)
		}
		return error(w_errors.trim('\n', al))
	}

	return '${ast.format(code_ast, ts, input_u8.buffer_u8, al)}\n'@(al)
}

// write_formatted writes `formatted_w_code` to `file` (keeps a temporary `<file>.bak`).
fn write_formatted(file string, formatted_w_code string, al mem.Allocator) ! {
	tmp := '${file}.tmp'@(al)

	os.cp(file, tmp, allocator: al)!
	os.write_file(tmp, formatted_w_code, al)!
	ts := time.now().format_rfc3339(al).replace(':', '', al).replace('.', '_', al)
	w_bak_file_dir := os.join_path(os.w_tmp_dir(al), 'wfmt', ts, al)
	os.mkdir_all(w_bak_file_dir, allocator: al)!
	w_bak_file := os.join_path(w_bak_file_dir, '${os.base(file, al)}.${time.now().unix()}.bak'@(al), al)
	os.cp(file, w_bak_file, allocator: al) or {
		os.rm(tmp, al) or {}
		return error('failed copying "${file}" to "${w_bak_file}": ${err.msg()}'@error)
	}

	// NOTE: move via copy instead of mv/rename, so it works across devices/partitions
	os.mv_by_cp(tmp, file, allocator: al) or { return error('failed moving "${tmp}" to "${file}": ${err.msg()}'@error) }
}
