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

@[params]
struct RunConfig {
	dump        bool
	backtrace   bool
	no_parallel bool
	defines     map[string]string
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
	opt, _ := flag.to_struct[Options](args_with_wflags(), skip: 1)!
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
	paths := opt.paths
	if paths.len >= 1 {
		file_path_or_code := paths[0]
		program_args := paths[1..]
		if !opt.interpret && os.is_file(file_path_or_code) {
			// TODO: add w run input_file.w <args>, so we can support "real" args...
			mut arg_list := [file_path_or_code]
			arg_list << program_args
			defines['__w_args'] = arg_list.join('\n')
			w_in := w.Input{
				source: file_path_or_code
				type:   .file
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
				eprintln('It looks like you are trying to compile a file that does not exist. Use `w -e` to force W into interpreter mode')
				exit(1)
			}
			// TODO: add w run input_file.w <args>, so we can support "real" args...
			mut arg_list := ['w']
			arg_list << program_args
			defines['__w_args'] = arg_list.join('\n')
			w_in := w.Input{
				source: file_path_or_code
				type:   .code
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
	} else {
		run_repl(opt)!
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

fn run(input w.Input, config RunConfig) ! {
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
fn save_bc(input w.Input, out_uri string, config RunConfig) ! {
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
fn load_bc(in_uri string, config RunConfig) ! {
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
