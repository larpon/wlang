// Copyright(C) 2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package

// comptime_backend_run is a small helper application for transpiling a W program file to C using a certain comptime (`$run`) backend.
// wlang has three backends for running code at *compile time* so this helper makes it a bit easier to run tests in
// parallel using the OS. See, for example, `tests/cat/comptime_backend_c_test.w`
$import os
$import w
$import w.cgen
$import w.code

c_usage :: 'usage: comptime_backend_run <vm|c|jit> <file.w> <out_file>'

fn main() {
	args := arguments()
	if args.len != 4 || (args[1] != 'vm' && args[1] != 'c' && args[1] != 'jit') {
		eprintln(c_usage)
		exit(2)
	}
	comptime_backend :: match args[1] {
		'vm' { w.Backend.vm }
		'jit' { .jit }
		else { .c }
	}
	file := args[2]
	defines := #[string]string{}
	defines[w.c_program_args_define] = file
	res := code.transpile_c(
		input:                w.Input{
			source: file
			type:   .file
		}
		defines:              defines
		comptime_backend:     comptime_backend
		has_comptime_backend: true
	) or {
		eprintln(err.msg())
		exit(1)
	}
	name := os.file_name(file)
	base := '${name.substr(0, name.last_index('.') or { int(name.len) })}_ct_${args[1]}'
	bin := cgen.build(res, base: base) or {
		eprintln(err.msg())
		exit(1)
	}
	r :: os.execute(os.quoted_path(bin))
	os.rm(bin) or {}
	if r.exit_code != 0 {
		eprintln('exit code ${r.exit_code}:\n${r.output}')
		exit(1)
	}
	os.write_file(args[3], r.output, context.temp_allocator) or {
		eprintln(err.msg())
		exit(1)
	}
}
