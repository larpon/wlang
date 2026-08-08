// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
module main

import readline
import os
import flag
import w
import w.vm
import w.code
import w.errors
import w.iostream
import w.ast
import w.lexer
import w.parser
import w.facts as _ { Facts }

@[params]
struct VMConfig {
	dump        bool
	backtrace   bool
	no_parallel bool
	defines     map[string]string
}

@[params]
struct CConfig {
	backend      w.Backend
	program_args []string
	defines      map[string]string
	backtrace    bool
	no_parallel  bool
	cc           string // for explicitly setting the used C compiler
}

@[params]
struct Options {
	dump        bool
	backtrace   bool
	help        bool     @[short: h]
	load        []string @[short: l]
	define      []string @[short: d]
	no_parallel bool
	paths       []string @[tail]
	interpret   bool     @[only: e]
	save_bc     string
	load_bc     string
	backend     string = 'vm' @[short: b]      // 'vm' = bytecode VM (default), 'c'/'C' = transpile to C99
	cc          string // `--cc=gcc` or `--cc="zig cc"`
}

fn args_with_wflags() []string {
	args := arguments()
	wflags := os.getenv('WFLAGS').fields()
	if wflags.len == 0 {
		return args
	}
	mut out := [args[0]]
	out << wflags
	out << args[1..]
	return out
}

// run_arg_index returns the index of the first `run` token in `raw`, or -1 if absent.
fn run_arg_index(raw []string) int {
	for i in 1 .. raw.len {
		if raw[i] == 'run' {
			return i
		}
	}
	return -1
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
	raw_args := arguments()
	if raw_args.len >= 2 && raw_args[1] == 'fmt' {
		fmt_cmd(raw_args[2..]) or {
			eprintln('fmt failed:\n${err.msg()}')
			exit(1)
		}
		return
	}
	raw := args_with_wflags()
	ri := run_arg_index(raw)
	is_run := ri >= 0
	// w flags are parsed only from the args *before* `run`. Everything after `run` is the program input and its arguments / flags
	flag_args := if is_run { raw[..ri] } else { raw }
	opt, no_matches := flag.to_struct[Options](flag_args, skip: 1)!
	unknown_flags := no_matches.filter(it.starts_with('-'))
	if unknown_flags.len > 0 {
		eprintln('unknown flag(s): ${unknown_flags.join(', ')}')
		exit(64) // "Command-line usage error"
	}
	if opt.help {
		println(flag.to_doc[Options]()!)
		exit(0)
	}
	if opt.save_bc != '' && opt.load_bc != '' {
		eprintln('--save-bc and --load-bc are mutually exclusive')
		exit(64) // "Command-line usage error"
	}
	mut defines := parse_defines(opt.define)
	if opt.load_bc != '' {
		if opt.paths.len > 0 {
			eprintln('--load-bc does not accept a source path (got: ${opt.paths.join(', ')})')
			exit(64) // "Command-line usage error"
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
		if ri + 1 >= raw.len {
			eprintln('`wlang run` requires a file or code argument. Usage: wlang <flags> run <file.w> [args]')
			exit(64) // "Command-line usage error"
		}
		file_path_or_code = raw[ri + 1]
		if file_path_or_code.starts_with('-') {
			eprintln('flags must appear before `run`; found `${file_path_or_code}` after `run`. Usage: wlang <flags> run <file.w> [args]')
			exit(64) // "Command-line usage error"
		}
		program_args = raw[ri + 2..].clone()
	} else {
		if opt.paths.len == 0 {
			run_repl(opt)!
			return
		}
		if !opt.interpret {
			eprintln('use `wlang run <file.w>` to build and run W programs')
			exit(64) // "Command-line usage error"
		}
		file_path_or_code = opt.paths[0]
		program_args = opt.paths[1..].clone()
	}
	if !opt.interpret && os.is_file(file_path_or_code) {
		mut arg_list := [file_path_or_code]
		arg_list << program_args
		defines['__w_args'] = arg_list.join('\n')
		w_in := w.Input{
			source: file_path_or_code
			type:   .file
		}
		backend := w.Backend.from(opt.backend) or {
			eprintln('unknown backend "${opt.backend}" (use `vm` or `c`)')
			exit(64) // "Command-line usage error"
		}
		match backend {
			.c {
				run_c(w_in,
					backend:      backend
					program_args: program_args
					defines:      defines
					backtrace:    opt.backtrace
					no_parallel:  opt.no_parallel
					cc:           opt.cc
				) or {
					eprintln('backend ${opt.backend} failed:\n${err.msg()}')
					exit(1)
				}
				return
			}
			.vm {} // fall through to the bytecode VM below
		}
		if opt.save_bc != '' {
			save_bc(w_in, opt.save_bc,
				dump:        opt.dump
				backtrace:   opt.backtrace
				no_parallel: opt.no_parallel
				defines:     defines
			) or {
				eprintln('save-bc failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		run(w_in,
			dump:        opt.dump
			backtrace:   opt.backtrace
			no_parallel: opt.no_parallel
			defines:     defines
		) or {
			eprintln('run_file failed:\n${err.msg()}')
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
		backend := w.Backend.from(opt.backend) or {
			eprintln('unknown backend "${opt.backend}" (use `vm` or `c`)')
			exit(64) // "Command-line usage error"
		}
		match backend {
			.c {
				run_c(w_in,
					backend:      backend
					program_args: program_args
					defines:      defines
					backtrace:    opt.backtrace
					no_parallel:  opt.no_parallel
					cc:           opt.cc
				) or {
					eprintln('backend ${opt.backend} failed:\n${err.msg()}')
					exit(1)
				}
				return
			}
			.vm {} // fall through to the bytecode VM below
		}
		if opt.save_bc != '' {
			save_bc(w_in, opt.save_bc,
				dump:        opt.dump
				backtrace:   opt.backtrace
				no_parallel: opt.no_parallel
				defines:     defines
			) or {
				eprintln('save-bc failed:\n${err.msg()}')
				exit(1)
			}
			return
		}
		run(w_in,
			dump:        opt.dump
			backtrace:   opt.backtrace
			no_parallel: opt.no_parallel
			defines:     defines
		) or {
			eprintln('run_code failed:\n${err.msg()}')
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
			defines:     defines
		) or {
			eprintln('run failed:\n${err.msg()}')
			continue
		}
		source << line.trim_space()
	}
}

fn run(input w.Input, config VMConfig) ! {
	mut r, mut v, facts := code.interpret(
		input:     input
		defines:   config.defines
		parallel:  !config.no_parallel
		vm_config: vm.Config{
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
		eprintln('[${r}] ' + v.stack_last_popped().string())
	}
	v.shutdown()
}

// build_c transpiles `input` to C99 and compiles it and returns the path to the compiled binary.
fn build_c(input w.Input, config CConfig) !string {
	match config.backend {
		.c {}
		.vm {
			return error('unsupported target backend "${config.backend}" (only `.c` is supported here)')
		}
	}
	mut defs := config.defines.clone()
	prog_name := if input.type == .file { input.source } else { 'wlang' }
	mut arg_list := [prog_name]
	arg_list << config.program_args
	defs['__w_args'] = arg_list.join('\n')
	res := code.transpile_c(
		input:     input
		defines:   defs
		parallel:  !config.no_parallel
		vm_config: vm.Config{
			enable_backtrace: config.backtrace
		}
	)!
	base := if input.type == .file {
		os.file_name(input.source).all_before_last('.')
	} else {
		'w_program'
	}
	work := os.join_path(os.temp_dir(), 'w-cgen')
	os.mkdir_all(work) or {}

	// NOTE: use PID to avoid any parallel access issues
	pid := os.getpid().str()
	c_path := os.join_path(work, '${base}_${pid}.c')
	bin_path := os.join_path(work, '${base}_${pid}')
	os.write_file(c_path, res.source)!
	mut cmd := []string{}
	if config.cc != '' {
		// NOTE: `cc` may be `zig cc`
		fields := config.cc.fields()
		exe := os.find_abs_path_of_executable(fields[0]) or {
			return error('C compiler "${fields[0]}" not found (from --cc="${config.cc}")')
		}
		cmd << exe
		cmd << fields[1..]
	} else {
		exe := os.find_abs_path_of_executable('tcc') or {
			os.find_abs_path_of_executable('cc') or {
				return error('no C compiler found (looked for tcc, cc)')
			}
		}
		cmd << exe
	}
	cmd << [c_path, '-o', bin_path]
	cmd << res.cflags
	cmd << res.ldflags
	comp := os.execute(cmd.join(' '))
	if comp.exit_code != 0 {
		return error('C compilation failed:\n${comp.output}\n--- command ---\n${cmd.join(' ')}')
	}
	os.mv(c_path, os.join_path(work, base + '.c')) or {}
	return bin_path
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
		input:     input
		defines:   config.defines
		parallel:  !config.no_parallel
		vm_config: vm.Config{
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
		eprintln('[${r}] ${v.stack_last_popped().string()}')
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
			'-h', '--help' {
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
	// defer { unsafe { p.free() } }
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

// write_formatted rewrites `file` in place via a temporary file, keeping the original as `<file>.bak`.
fn write_formatted(file string, formatted string) ! {
	tmp := file + '.tmp'
	os.write_file(tmp, formatted)!
	os.mv(file, file + '.bak')!
	os.mv(tmp, file) or {
		// restore the original on failure so we never leave the input missing
		os.mv(file + '.bak', file) or { return err }
		return err
	}
}
