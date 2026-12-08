// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// wbc_run is a small helper application for excersizing W program file via the W software VM either directly or through `.wbc` bytes.
// See, for example, `tests/wbc/wbc_test.w`
$import w
$import w.bytecode.vm
$import w.code

c_usage :: 'usage: wbc_run <direct|wbc|compile|load> <file.w> [name=value ...]'

fn main() {
	args := arguments()
	if args.len < 3 {
		eprintln(c_usage)
		exit(2)
	}
	mode :: args[1]
	defines := #[string]string{}
	for i in 3..args.len {
		eq := args[i].index('=') or {
			eprintln(c_usage)
			exit(2)
		}
		defines[args[i].substr(0, eq)] = args[i].substr(eq + 1, int(args[i].len))
	}
	config := code.Config{
		input:    w.Input{
			source: args[2]
			type:   .file
		}
		defines:  defines
		parallel: false
	}
	if mode == 'direct' {
		i := code.interpret(config) or {
			eprintln(err.msg())
			exit(1)
		}
		report(&i.vm, i.result)
		i.shutdown()
	} else if mode == 'wbc' {
		bytes := code.to_wbc(config) or {
			eprintln(err.msg())
			exit(1)
		}
		ran := code.run_wbc(bytes, vm.Config{}) or {
			eprintln(err.msg())
			exit(1)
		}
		report(&ran.loaded.vm, ran.result)
		ran.loaded.shutdown()
	} else if mode == 'compile' {
		compiled := code.compile(config) or {
			eprintln(err.msg())
			exit(1)
		}
		compiled.free()
	} else if mode == 'load' {
		bytes := code.to_wbc(config) or {
			eprintln(err.msg())
			exit(1)
		}
		l := code.load_wbc(bytes, vm.Config{}) or {
			eprintln(err.msg())
			exit(1)
		}
		l.shutdown()
	} else {
		eprintln(c_usage)
		exit(2)
	}
}

// report prints the runtime errors of `v` and the `[result] top of stack` line `wlang -dump` prints.
fn report(v &vm.VM, result vm.RunResult) {
	for e in v.errors {
		eprintln(e.text)
	}
	eprintln('[${result}] ${v.format_value(v.stack_last_popped())}')
}
