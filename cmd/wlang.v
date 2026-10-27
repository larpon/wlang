// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module main

import readline
import os
import time
import w
import w.vm
import w.code
import w.errors
import w.iostream
import w.ast
import w.lexer
import w.parser
import w.cgen
import w.target
import w.cli
import w.exe
import w.facts as _ { Facts }

const version_info = 'wlang v0.0.1 built with V'
const exit_code_cli_usage_error = 64 // "Command-line usage error"

@[params]
struct VMConfig {
	dump             bool
	backtrace        bool
	no_parallel      bool
	prod             bool
	defines          map[string]string
	comptime_backend ?w.Backend
}

@[params]
struct CConfig {
	runtime_backend  w.Backend
	program_args     []string
	defines          map[string]string
	backtrace        bool
	no_parallel      bool
	cc               string   // for explicitly setting the used C compiler
	cflags           []string // C compiler flags
	ldflags          []string // linker flags
	prod             bool
	comptime_backend ?w.Backend
	bake_args        bool = true // bake `__w_args` (false for `-o` binaries that use *runtime* C argv/argc)
}

struct Options {
mut:
	dump             bool
	backtrace        bool
	help             bool
	load             []string
	define           []string
	no_parallel      bool
	paths            []string // the input and the program arguments, without a command
	interpret        bool
	save_bc          string
	load_bc          string
	output           string
	backend          string = 'vm' // 'vm' = bytecode VM (default), 'c'/'C' = transpile to C99
	cc               string
	cflags           []string
	ldflags          []string
	os               string
	arch             string
	comptime_backend string
	prod             bool
	no_bounds        bool
	version          bool
}

const c_flags = [
	cli.Flag{'help', 'h', .toggle, 'show this help'},
	cli.Flag{'version', 'v', .toggle, 'show the version'},
	cli.Flag{'interpret', 'e', .toggle, 'the input is W code, not a file'},
	cli.Flag{'backend', 'b', .value, '`vm` (default) or `c`'},
	cli.Flag{'output', 'o', .value, 'write an executable, C source (`.c`) or bytecode (`.wbc`) to the path'},
	cli.Flag{'define', 'd', .list, 'compile time define `name` or `name=value`'},
	cli.Flag{'load', 'l', .list, 'load a file into the REPL'},
	cli.Flag{'cc', '', .value, 'C compiler of the C backend, e.g. `gcc` or `"zig cc"`'},
	cli.Flag{'cflags', '', .list, 'C compiler flags'},
	cli.Flag{'ldflags', '', .list, 'linker flags'},
	cli.Flag{'os', '', .value, 'target OS of a `-o` build (defines `@os.<os>`)'},
	cli.Flag{'arch', '', .value, 'target architecture of a `-o` build (defines `@arch.<arch>`)'},
	cli.Flag{'comptime-backend', '', .value, 'backend running `\$run` code, `vm` or `c`'},
	cli.Flag{'prod', '', .toggle, 'optimized build without asserts'},
	cli.Flag{'backtrace', '', .toggle, 'print a backtrace on panics and failed asserts'},
	cli.Flag{'no-bounds-checking', '', .toggle, 'build without array, fixed array and other bounds checks'},
	cli.Flag{'dump', '', .toggle, 'dump the compiled bytecode'},
	cli.Flag{'no-parallel', '', .toggle, 'compile without threads'},
	cli.Flag{'save-bc', '', .value, 'save the compiled bytecode to the path'},
	cli.Flag{'load-bc', '', .value, 'run bytecode saved with `-save-bc`'},
]

// set sets the option of the flag named `name` (a `c_flags` name) to `value`.
fn (mut o Options) set(name string, value string) {
	match name {
		'help' { o.help = true }
		'version' { o.version = true }
		'interpret' { o.interpret = true }
		'backend' { o.backend = value }
		'output' { o.output = value }
		'define' { o.define << value }
		'load' { o.load << value }
		'cc' { o.cc = value }
		'cflags' { o.cflags << value }
		'ldflags' { o.ldflags << value }
		'os' { o.os = value }
		'arch' { o.arch = value }
		'comptime-backend' { o.comptime_backend = value }
		'prod' { o.prod = true }
		'backtrace' { o.backtrace = true }
		'no-bounds-checking' { o.no_bounds = true }
		'dump' { o.dump = true }
		'no-parallel' { o.no_parallel = true }
		'save-bc' { o.save_bc = value }
		'load-bc' { o.load_bc = value }
		else { panic('(${@FILE_LINE}) unhandled flag `-${name}`') }
	}
}

// Cli is the parsed command line of `wlang`.
struct Cli {
mut:
	opts    Options
	flags   []string // the `wlang` flags as given (`W_FLAGS` first), to pass them on to another `wlang`
	command string   // `run`, `test`, `fmt`, or `''`
	rest    []string // everything after the command (or from the first non flag on), `wlang` does not parse it
}

// parse_cli parses `W_FLAGS` and the command line `args` (without the executable), see `cli.parse`.
fn parse_cli(args []string) !Cli {
	p := cli.parse(args, c_flags, env: 'W_FLAGS', commands: ['run', 'test', 'fmt'], program: 'wlang')!
	mut c := Cli{
		flags:   p.flags
		command: p.command
		rest:    p.rest
	}
	for v in p.values {
		c.opts.set(v.name, v.value)
	}
	if c.command == '' {
		c.opts.paths = c.rest
	}
	return c
}

// usage returns the `wlang -h` text.
fn usage() string {
	return cli.usage('Usage: wlang [flags] run <file.w> [program arguments]
       wlang [flags] -o <output> <file.w>
       wlang [flags] -e <code> [program arguments]
       wlang [flags] test [test runner flags] <dirs or files>
       wlang fmt [-w] <file.w | dir> ...
       wlang [flags]  (REPL)

Flags (also read from `W_FLAGS`, a repeated flag takes the last value):',
		c_flags)
}

// test_cmd runs `cmd/wtest` (building it first if needed) with the arguments after `test`.
fn test_cmd(cl Cli) ! {
	wlang := exe.w()!

	root := exe.root() or { os.getwd() }
	cmd_dirs := [os.dir(wlang), os.join_path(os.getwd(), 'cmd'),
		os.join_path(root, 'cmd')]
	cmd_dir := cmd_dirs.filter(os.is_file(os.join_path(it, 'wtest.w')))[0] or {
		return error('`wtest.w` not found in any of ${cmd_dirs}')
	}
	wtest_src := os.join_path(cmd_dir, 'wtest.w')
	wtest := os.join_path(cmd_dir, 'wtest')
	mut sources := [wlang, wtest_src]
	sources << os.walk_ext(os.join_path(cmd_dir, '..', 'modules', 'w', 'test'), '.w')
	wtest_mod := if os.exists(wtest) { os.file_last_mod_unix(wtest) } else { i64(0) }
	if sources.any(os.file_last_mod_unix(it) > wtest_mod) {
		// `cmd/wtest` is built with the C compiler the tests use
		mut build := []string{}
		if cl.opts.cc != '' {
			build << '-cc ${os.quoted_path(cl.opts.cc)}'
		}
		for f in cl.opts.cflags {
			build << '-cflags ${os.quoted_path(f)}'
		}
		for f in cl.opts.ldflags {
			build << '-ldflags ${os.quoted_path(f)}'
		}
		res := os.execute('${os.quoted_path(wlang)} ${build.join(' ')} -b c -o ${os.quoted_path(wtest)} ${os.quoted_path(wtest_src)}')
		if res.exit_code != 0 {
			return error('building ${wtest} failed:\n${res.output}')
		}
	}
	os.setenv('W_TEST_WFLAGS', cl.flags.map(os.quoted_path(it)).join(' '), true)
	os.execvp(wtest, cl.rest)!
}

fn parse_defines(raw []string) map[string]string {
	mut defines := map[string]string{}
	for d in raw {
		eq := d.index_u8(`=`)
		if eq > 0 {
			defines[d[..eq]] = d[eq + 1..]
		} else {
			defines[d] = 'true'
		}
	}
	return defines
}

fn main() {
	// `wlang` is *the* W executable. Setting it here allows for child processes to locate it via `W_EXE`
	// TODO: this is not as straightforward as first thought. Maybe `exe.w` should be different?
	exe.w(setenv: true) or { panic(err) }
	exe.root(setenv: true) or {}
	cl := parse_cli(arguments()[1..]) or {
		eprintln(err.msg())
		exit(exit_code_cli_usage_error)
	}
	opt := cl.opts
	if opt.version {
		println(version_info)
		exit(0)
	}
	if opt.help {
		println(usage())
		exit(0)
	}
	match cl.command {
		'fmt' {
			fmt_cmd(cl.rest) or {
				eprintln('fmt failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		'test' {
			test_cmd(cl) or {
				eprintln('test failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		else {}
	}
	is_run := cl.command == 'run'
	if opt.save_bc != '' && opt.load_bc != '' {
		eprintln('-save-bc and -load-bc are mutually exclusive')
		exit(exit_code_cli_usage_error)
	}
	if opt.output != '' && (opt.save_bc != '' || opt.load_bc != '') {
		eprintln('-o/-output can not be combined with -save-bc or -load-bc')
		exit(exit_code_cli_usage_error)
	}
	mut defines := parse_defines(opt.define)
	if opt.backtrace {
		defines[w.c_backtrace_define] = 'true'
	}
	if opt.no_bounds {
		defines[w.c_no_bounds_checking_define] = 'true'
	}
	if opt.os != '' {
		if opt.os !in cgen.target_oses {
			eprintln('unknown -os "${opt.os}" (use one of ${cgen.target_oses[..].join(', ')})')
			exit(exit_code_cli_usage_error)
		}
		if cgen.is_cross_os(opt.os) && (is_run || opt.output == '' || opt.output.ends_with('.wbc')) {
			eprintln('-os ${opt.os} only builds executables or C source with -o, running them is not supported')
			exit(exit_code_cli_usage_error)
		}
		defines[w.c_target_os_define] = opt.os
	}
	if opt.arch != '' {
		if opt.arch !in target.arches {
			eprintln('unknown -arch "${opt.arch}" (use one of ${target.arches.join(', ')})')
			exit(exit_code_cli_usage_error)
		}
		if cgen.is_cross_arch(opt.arch)
			&& (is_run || opt.output == '' || opt.output.ends_with('.wbc')) {
			eprintln('-arch ${opt.arch} only builds executables or C source with -o, running them is not supported')
			exit(exit_code_cli_usage_error)
		}
		defines[w.c_target_arch_define] = opt.arch
	}
	if opt.load_bc != '' {
		if opt.paths.len > 0 {
			eprintln('-load-bc does not accept a source path (got: ${opt.paths.join(', ')})')
			exit(exit_code_cli_usage_error)
		}
		load_bc(opt.load_bc,
			dump:        opt.dump
			backtrace:   opt.backtrace
			no_parallel: opt.no_parallel
			defines:     defines
		) or {
			eprintln('load-bc failed:\n${err.msg()}')
			exit(1)
		}
		return
	}
	mut file_path_or_code := ''
	mut program_args := []string{}
	if is_run {
		// The input (file or code string) is the arg right after `run` and can not, currently, start with `-`.
		if cl.rest.len == 0 {
			eprintln('`wlang run` requires a file or code argument. Usage: wlang <flags> run <file.w> [args]')
			exit(exit_code_cli_usage_error)
		}
		file_path_or_code = cl.rest[0]
		if file_path_or_code.starts_with('-') {
			eprintln('flags must appear before `run`; found `${file_path_or_code}` after `run`. Usage: wlang <flags> run <file.w> [args]')
			exit(exit_code_cli_usage_error)
		}
		program_args = cl.rest[1..].clone()
	} else {
		if opt.paths.len == 0 {
			if opt.output != '' {
				eprintln('-o/-output requires an input file. Usage: wlang -o <path> <file.w>')
				exit(exit_code_cli_usage_error)
			}
			run_repl(opt)!
			return
		}
		if !opt.interpret && opt.output == '' {
			eprintln('use `wlang run <file.w>` to build and run W programs')
			exit(exit_code_cli_usage_error)
		}
		file_path_or_code = opt.paths[0]
		program_args = opt.paths[1..].clone()
	}
	backend := w.Backend.from(opt.backend) or {
		eprintln('unknown backend "${opt.backend}" (use `vm` or `c`)')
		exit(exit_code_cli_usage_error)
	}
	mut comptime_backend := ?w.Backend(none)
	if opt.comptime_backend != '' {
		comptime_backend = w.Backend.from(opt.comptime_backend) or {
			eprintln('unknown comptime backend "${opt.comptime_backend}" (use `vm` or `c`)')
			exit(exit_code_cli_usage_error)
		}
	}
	if !opt.interpret && os.is_file(file_path_or_code) {
		mut arg_list := [file_path_or_code]
		arg_list << program_args
		defines['__w_args'] = arg_list.join('\n')
		w_in := w.Input{
			source: file_path_or_code
			type:   .file
		}
		if opt.output != '' {
			build_to_output(w_in,
				out:              opt.output
				backend:          backend
				is_run:           is_run
				program_args:     program_args
				defines:          defines
				dump:             opt.dump
				backtrace:        opt.backtrace
				no_parallel:      opt.no_parallel
				cc:               opt.cc
				cflags:           opt.cflags
				ldflags:          opt.ldflags
				prod:             opt.prod
				comptime_backend: comptime_backend
			) or {
				eprintln('output failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		match backend {
			.c {
				run_c(w_in,
					runtime_backend:  backend
					program_args:     program_args
					defines:          defines
					backtrace:        opt.backtrace
					no_parallel:      opt.no_parallel
					cc:               opt.cc
					cflags:           opt.cflags
					ldflags:          opt.ldflags
					prod:             opt.prod
					comptime_backend: comptime_backend
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.vm {} // fall through to the bytecode VM below
		}
		if opt.save_bc != '' {
			save_bc(w_in, opt.save_bc,
				dump:             opt.dump
				backtrace:        opt.backtrace
				no_parallel:      opt.no_parallel
				defines:          defines
				prod:             opt.prod
				comptime_backend: comptime_backend
			) or {
				eprintln('save-bc failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		run(w_in,
			dump:             opt.dump
			backtrace:        opt.backtrace
			no_parallel:      opt.no_parallel
			defines:          defines
			prod:             opt.prod
			comptime_backend: comptime_backend
		) or {
			eprintln('${w.c_compilation_failed}\n${err.msg()}')
			exit(1)
		}
	} else {
		if !opt.interpret && file_path_or_code.ends_with('.w') {
			eprintln('It looks like you are trying to compile a file that does not exist. Use `wlang -e` to force W into interpreter mode')
			exit(1)
		}
		mut arg_list := ['wlang']
		arg_list << program_args
		defines['__w_args'] = arg_list.join('\n')
		w_in := w.Input{
			source: file_path_or_code
			type:   .code
		}
		if opt.output != '' {
			build_to_output(w_in,
				out:              opt.output
				backend:          backend
				is_run:           is_run
				program_args:     program_args
				defines:          defines
				dump:             opt.dump
				backtrace:        opt.backtrace
				no_parallel:      opt.no_parallel
				cc:               opt.cc
				cflags:           opt.cflags
				ldflags:          opt.ldflags
				prod:             opt.prod
				comptime_backend: comptime_backend
			) or {
				eprintln('output failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		match backend {
			.c {
				run_c(w_in,
					runtime_backend:  backend
					program_args:     program_args
					defines:          defines
					backtrace:        opt.backtrace
					no_parallel:      opt.no_parallel
					cc:               opt.cc
					cflags:           opt.cflags
					ldflags:          opt.ldflags
					prod:             opt.prod
					comptime_backend: comptime_backend
				) or {
					eprintln('${w.c_compilation_failed}\n${err.msg()}')
					exit(1)
				}
				return
			}
			.vm {} // fall through to the bytecode VM below
		}
		if opt.save_bc != '' {
			save_bc(w_in, opt.save_bc,
				dump:             opt.dump
				backtrace:        opt.backtrace
				no_parallel:      opt.no_parallel
				defines:          defines
				prod:             opt.prod
				comptime_backend: comptime_backend
			) or {
				eprintln('save-bc failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		run(w_in,
			dump:             opt.dump
			backtrace:        opt.backtrace
			no_parallel:      opt.no_parallel
			defines:          defines
			prod:             opt.prod
			comptime_backend: comptime_backend
		) or {
			eprintln('${w.c_compilation_failed}\n${err.msg()}')
			exit(1)
		}
	}
}

fn run_repl(opt Options) ! {
	defines := parse_defines(opt.define)
	mut rl := readline.Readline{}
	mut source := []string{}
	for file_to_load in opt.load {
		if !os.is_file(file_to_load) {
			return error('expected "${file_to_load}" to be a file')
		}
		source_code := os.read_file(file_to_load) or {
			return error('failed to load file "${file_to_load}": ${err.msg()}')
		}
		source << '// contents of file "${file_to_load}" follows:'
		source << source_code.split_into_lines()
		source << '// end of file "${file_to_load}"'
		if opt.dump {
			eprintln('loaded file "${file_to_load}"')
		}
	}
	for source_line in source.reverse() {
		rl.previous_lines << source_line.runes()
	}
	for {
		line := rl.read_line('>>> ') or { break }
		lines := source.join('\n') + '\n' + line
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
		) or {
			eprintln('${w.c_compilation_failed}\n${err.msg()}')
			continue
		}
		source << line.trim_space()
	}
}

fn run(input w.Input, config VMConfig) ! {
	mut r, mut v, facts := code.interpret(
		input:            input
		defines:          config.defines
		parallel:         !config.no_parallel
		prod:             config.prod
		comptime_backend: config.comptime_backend
		vm_config:        vm.Config{
			enable_backtrace: config.backtrace
		}
	)!
	if v.errors.len > 0 {
		mut w_errors := ''
		for error in v.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors)
	} else if config.dump {
		eprintln('[${r}] ' + v.format_value(v.stack_last_popped()))
	}
	v.shutdown()
}

// build_c transpiles `input` to C99 and compiles it and returns the path to the compiled binary.
fn build_c(input w.Input, config CConfig) !string {
	match config.runtime_backend {
		.c {}
		.vm {
			return error('unsupported target backend "${config.runtime_backend}" (only `.c` is supported here)')
		}
	}
	mut defs := config.defines.clone()
	if config.bake_args {
		prog_name := if input.type == .file { input.source } else { 'wlang' }
		mut arg_list := [prog_name]
		arg_list << config.program_args
		defs['__w_args'] = arg_list.join('\n')
	} else {
		defs.delete('__w_args')
	}
	res := code.transpile_c(
		input:            input
		defines:          defs
		parallel:         !config.no_parallel
		prod:             config.prod
		cc:               config.cc
		comptime_backend: config.comptime_backend
		vm_config:        vm.Config{
			enable_backtrace: config.backtrace
		}
	)!
	base := if input.type == .file {
		os.file_name(input.source).all_before_last('.')
	} else {
		'w_program'
	}
	return cgen.build(res,
		base:      base
		cc:        config.cc
		cflags:    config.cflags
		ldflags:   config.ldflags
		prod:      config.prod
		target_os: config.defines[w.c_target_os_define] or { '' }
	)
}

// run_c builds `input` to a C binary and runs it and exits with the exit code from the run program.
fn run_c(input w.Input, config CConfig) ! {
	bin_path := build_c(input, config)!
	mut run_argv := [bin_path]
	run_argv << config.program_args
	code_ret := os.system(run_argv.join(' '))
	os.rm(bin_path) or {} // the pid named binary is this run's only
	if code_ret != 0 {
		exit(code_ret)
	}
}

@[params]
struct OutputConfig {
	out              string
	backend          w.Backend
	is_run           bool
	program_args     []string
	defines          map[string]string
	dump             bool
	backtrace        bool
	no_parallel      bool
	cc               string
	cflags           []string
	ldflags          []string
	prod             bool
	comptime_backend ?w.Backend
}

// build_to_output builds `input` to the path given via `-o`/`-output`.
fn build_to_output(input w.Input, config OutputConfig) ! {
	mut out := config.out
	if os.is_dir(out) || out.ends_with(os.path_separator) {
		if !os.is_dir(out) {
			return error('output directory "${out}" does not exist')
		}
		base := if input.type == .file {
			os.file_name(input.source).all_before_last('.')
		} else {
			'w_program'
		}
		out = os.join_path(out.trim_string_right(os.path_separator), base)
	}
	if out.ends_with('.c') {
		if config.is_run {
			return error('cannot `run` a C source output (-o ${out})')
		}
		mut c_defines := config.defines.clone()
		c_defines.delete('__w_args')
		res := code.transpile_c(
			input:            input
			defines:          c_defines
			parallel:         !config.no_parallel
			prod:             config.prod
			cc:               config.cc
			comptime_backend: config.comptime_backend
			vm_config:        vm.Config{
				enable_backtrace: config.backtrace
			}
		)!
		os.write_file(out, res.source)!
		mut flags := res.cflags.clone()
		flags << config.cflags
		flags << res.ldflags
		flags << config.ldflags
		if flags.len > 0 {
			eprintln('note: compiling ${out} needs: ${flags.join(' ')}')
		}
		return
	}
	// `-o` decides output implicitly from extensions `.c` (above) is C source, `.wbc` is bytecode, all other is a native executable
	if config.backend == .c || !out.ends_with('.wbc') {
		bin_path := build_c(input,
			runtime_backend:  .c
			program_args:     config.program_args
			defines:          config.defines
			backtrace:        config.backtrace
			no_parallel:      config.no_parallel
			cc:               config.cc
			cflags:           config.cflags
			ldflags:          config.ldflags
			prod:             config.prod
			comptime_backend: config.comptime_backend
			bake_args:        false
		)!
		os.mv(bin_path, out) or {
			os.cp(bin_path, out)!
			os.rm(bin_path) or {}
		}
		if config.is_run {
			mut run_argv := [os.real_path(out)]
			run_argv << config.program_args
			code_ret := os.system(run_argv.join(' '))
			if code_ret != 0 {
				exit(code_ret)
			}
		}
		return
	}
	// `.wbc`
	bc_path := out
	save_bc(input, bc_path,
		dump:             config.dump
		backtrace:        config.backtrace
		no_parallel:      config.no_parallel
		defines:          config.defines
		prod:             config.prod
		comptime_backend: config.comptime_backend
	)!
	if config.is_run {
		load_bc(bc_path,
			dump:        config.dump
			backtrace:   config.backtrace
			no_parallel: config.no_parallel
			defines:     config.defines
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
fn open_out(uri string) !&iostream.IOStream {
	if uri == '-' {
		return iostream.new_from_stdout()
	}
	return iostream.open_file_write(uri)!
}

// open_in opens a *readable* / input `Stream` from `uri` and returns it on success, errors otherwise.
// See also: open_out
fn open_in(uri string) !&iostream.IOStream {
	if uri == '-' {
		return iostream.new_from_stdin()
	}
	return iostream.open_file_read(uri)!
}

// save_bc compiles the input and writes the .wbc bytes to the output stream at `out_uri`.
fn save_bc(input w.Input, out_uri string, config VMConfig) ! {
	mut outs := open_out(out_uri)!
	defer {
		outs.close()
	}
	cfg := code.Config{
		input:            input
		defines:          config.defines
		parallel:         !config.no_parallel
		prod:             config.prod
		comptime_backend: config.comptime_backend
		vm_config:        vm.Config{
			enable_backtrace: config.backtrace
		}
	}
	code.save_to_stream(cfg, mut outs)!
}

// load_bc reads a .wbc byte stream from `in_uri` and runs it.
fn load_bc(in_uri string, config VMConfig) ! {
	mut src := open_in(in_uri)!
	defer {
		src.close()
	}
	mut r, mut v := code.run_from_stream(mut src, vm.Config{
		enable_backtrace: config.backtrace
	})!
	defer {
		v.shutdown()
	}
	if v.errors.len > 0 {
		mut emsg := ''
		for e in v.errors {
			emsg += e.text + '\n'
		}
		return error(emsg)
	}
	if config.dump {
		eprintln('[${r}] ${v.format_value(v.stack_last_popped())}')
	}
}

// fmt_cmd implements `wlang fmt [-w] <file.w | dir | . | ..> ...`.
fn fmt_cmd(args []string) ! {
	mut write := false
	mut paths := []string{}
	for arg in args {
		match arg {
			'-w' {
				write = true
			}
			'-h', '-help' {
				println('Usage: wlang fmt [-w] <file.w | dir | . | ..> ...')
				return
			}
			else {
				paths << arg
			}
		}
	}
	if paths.len == 0 {
		return error('no input paths given. Usage: wlang fmt [-w] <file.w | dir | . | ..> ...')
	}
	mut files := []string{}
	for path in paths {
		if os.is_dir(path) {
			files << os.walk_ext(path, '.w')
		} else if os.is_file(path) {
			files << path
		} else {
			return error('"${path}" is not a file or directory')
		}
	}
	if files.len == 0 {
		return error('no `.w` files found in the given path(s)')
	}
	for file in files {
		formatted := format_w_file(file)!
		if write {
			write_formatted(file, formatted)!
			eprintln('formatted ${file}')
		} else {
			print(formatted)
		}
	}
}

// format_w_file lexes and parses `path` in formatter mode and returns its formatted source.
fn format_w_file(path string) !string {
	mut facts := Facts.new()
	input := w.Input{
		source: path
		type:   .file
	}
	input_id := facts.register_input(input)
	input_u8 := input.to(.buffer_u8)!

	mut l := lexer.make(input_id: input_id, buffer: input_u8.buffer_u8)
	tokens := l.lex_all()
	defer { unsafe { tokens.free() } }
	if l.errors.len > 0 {
		mut w_errors := ''
		for error in l.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut p := parser.make(
		tokens: tokens
		buffer: l.buffer
		facts:  facts
		mode:   .fmt
	)
	defer { unsafe { p.free() } }
	program_ast := p.parse()!
	defer { unsafe { program_ast.free() } }
	if p.errors.len > 0 {
		mut w_errors := ''
		for error in p.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	mut fmt := ast.Fmt{}
	return fmt.format(program_ast, l.buffer) + '\n'
}

// write_formatted writes `formatted_w_code` to `file` (keeps a temporary `<file>.bak`).
fn write_formatted(file string, formatted_w_code string) ! {
	tmp := file + '.tmp'
	os.write_file(tmp, formatted_w_code)!
	ts := time.now().format_rfc3339().replace(':', '').replace('.', '_')
	w_bak_file_dir := os.join_path(os.vtmp_dir(), 'wfmt', ts)
	os.mkdir_all(w_bak_file_dir)!
	w_bak_file := os.join_path(w_bak_file_dir, '${os.base(file)}.${time.now().unix()}.bak')
	os.cp(file, w_bak_file) or {
		os.rm(tmp) or {}
		return error('failed copying "${file}" to "${w_bak_file}": ${err.msg()}')
	}
	mut perms_to_restore := u32(0)
	$if !windows {
		perms_to_restore = os.inode(file).bitmask()
	}
	// NOTE: move via copy instead of mv/rename, so it works across devices/partitions
	os.mv_by_cp(tmp, file) or { return error('failed moving "${tmp}" to "${file}": ${err.msg()}') }
	$if !windows {
		os.chmod(file, int(perms_to_restore))!
	}
}
