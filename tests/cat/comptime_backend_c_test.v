// Copyright(C) 2025-2026 Lars Pontoppidan. All rights reserved.
// Use of this source code is governed by an MIT license file distributed with this software package
// vtest vflags: -d exit_after_panic_message
import os
import runtime
import w
import w.code
import w.cgen
import w.util

const c_common_tests_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'common'))

const c_num_workers = runtime.nr_cpus()

fn build_and_run(file string, comptime_backend w.Backend) !string {
	res := code.transpile_c(
		input:            w.Input{
			source: file
			type:   .file
		}
		defines:          {
			'__w_args': file
		}
		comptime_backend: comptime_backend
	)!
	base := '${os.file_name(file).all_before_last('.')}_ct_${comptime_backend}'
	bin := cgen.build(res, base: base)!
	defer {
		os.rm(bin) or {}
	}
	r := os.execute(os.quoted_path(bin))
	if r.exit_code != 0 {
		return error('exit code ${r.exit_code}:\n${r.output}')
	}
	return r.output
}

fn comptime_run_files() []string {
	mut files := []string{}
	for file in os.walk_ext(c_common_tests_path, '.w') {
		name := os.file_name(file)
		if name.starts_with('error_') || name.contains('_infinite_') {
			continue
		}
		source := os.read_file(file) or { continue }
		if !source.contains('\$run') {
			continue
		}
		files << file
	}
	return files
}

fn test_comptime_backends_agree() {
	if _ := cgen.cc_command('', false) {
	} else {
		eprintln('[SKIP] ${@FN}: no C compiler available: ${err.msg()}')
		return
	}
	files := comptime_run_files()
	assert files.len > 0, 'no `\$run` test files found in ${c_common_tests_path}'
	eprintln('[INFO] ${files.len} `\$run` test files')

	// run each in child process so the OS reclaims memory on exit...
	results := util.spawn_jobs(files, c_num_workers, 'comptime_backend_c', fn (file string) string {
		vm_out := build_and_run(file, .vm) or { return 'Ecomptime VM: ${err.msg()}' }
		c_out := build_and_run(file, .c) or { return 'Ecomptime C: ${err.msg()}' }
		if vm_out != c_out {
			return 'Estdout differs:\n--- comptime VM ---\n${vm_out}\n--- comptime C ---\n${c_out}'
		}
		return 'O'
	}) or { return }

	mut errs := []string{}
	for i, r in results {
		if r == '' {
			errs << '[ERROR] ${files[i]}:\n<child produced no result (crashed?)>'
		} else if r.starts_with('E') {
			errs << '[ERROR] ${files[i]}:\n${r[1..]}'
		}
	}
	if errs.len > 0 {
		for e in errs {
			eprintln(e)
		}
		panic('[ERROR] ${errs.len} of ${files.len} `\$run` test file(s) differ between comptime backends')
	}
	assert true
}

fn test_comptime_run_rejects_non_value_results() {
	sources := {
		'struct Node {\n\tvalue int\n\tnext  &Node\n}\n\nfn make() Node {\n\treturn Node{}\n}\n\nx :: \$run make()\n\nfn main() {\n\tprintln(x.value)\n}\n': 'field "Node.next": (comptime_exec.v:'
		'struct Row {\n\tcells [2][]int\n}\n\nfn make() Row {\n\treturn Row{}\n}\n\nx :: \$run make()\n\nfn main() {\n\tprintln(x.cells.len)\n}\n':          '"[]int" is not a primitive, `string`, struct or fixed-size array'
	}
	for source, reason in sources {
		for backend in [w.Backend.vm, .c] {
			code.transpile_c(
				input:            w.Input{
					source: source
					type:   .code
				}
				comptime_backend: backend
			) or {
				assert err.msg().contains('(no references)'), err.msg()
				assert err.msg().contains(reason), err.msg()
				continue
			}
			assert false, 'expected `\$run` to reject the result type of:\n${source}'
		}
	}
}
