module main

import readline
import os
import flag
import w.vm

@[params]
struct RunConfig {
	is_file bool
	dump    bool
}

@[params]
struct Options {
	dump  bool
	help  bool     @[short: h]
	paths []string @[tail]
}

fn main() {
	opt, _ := flag.to_struct[Options](arguments(), skip: 1)!
	if opt.help {
		println(flag.to_doc[Options]()!)
		exit(0)
	}
	paths := opt.paths
	if paths.len > 1 {
		println('Usage: w [source_code_or_file.w]')
		exit(64)
	} else if paths.len == 1 {
		file_path_or_code := paths[0]
		if os.is_file(file_path_or_code) {
			run(file_path_or_code, is_file: true, dump: opt.dump) or {
				eprintln('run_file failed:\n${err.msg()}')
				exit(1)
			}
		} else {
			run(file_path_or_code, dump: opt.dump) or {
				eprintln('run_code failed:\n${err.msg()}')
				exit(1)
			}
		}
	} else {
		run_repl(opt)!
	}
}

fn run_repl(opt Options) ! {
	mut rl := readline.Readline{}
	mut source := []string{}
	for {
		line := rl.read_line('>>> ') or { break }
		lines := source.join('\n') + '\n' + line
		run(lines, dump: opt.dump) or {
			eprintln('run failed:\n${err.msg()}')
			continue
		}
		source << line.trim_space()
	}
}

fn run(source string, config RunConfig) ! {
	mut source_code := ''
	mut file_path := ''
	if config.is_file {
		source_code = os.read_file(source)!
		file_path = source
	} else {
		source_code = source
		file_path = '<memory>'
	}
	mut v := vm.make()
	r := v.interpret(source: source_code, file: file_path) or {
		return error('VM interpreter failed: ${err.msg()}')
	}
	if v.errors.len > 0 {
		for error in v.errors {
			eprintln(error)
		}
	}
	if config.dump {
		dump(r)
	}
	v.shutdown()
}
