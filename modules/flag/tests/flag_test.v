// vtest vflags: -d exit_after_panic_message
// TODO: make this a native W `_test.w` for both C and VM...
// NOTE: also mostly already checked in cmd_wlang_c_vs_vm_test.v but 2 bugs are still known...
import os
import runtime
import w
import w.vm
import w.code
import w.errors
import w.util

const c_flag_module_root = os.real_path(os.join_path(@VMODROOT, 'modules', 'flag'))

const c_num_workers = runtime.nr_cpus()

fn run(file string) ! {
	eprintln('[INFO] running ${file}')

	input := w.Input{
		source: file
		type:   .file
	}

	r, mut v, mut facts := code.interpret(
		vm_config: vm.Config{
			std: w.Std.err // Avoids noisy W `println` output
		}
		input:     input
	) or { return error('code interpret failed: ${err.msg()}') }
	defer {
		facts.free()
	}
	defer {
		v.shutdown()
	}
	if v.errors.len > 0 {
		mut w_errors := ''
		for error in v.errors {
			w_errors += errors.pretty(facts, error) + '\n'
		}
		return error(w_errors.trim('\n'))
	}

	assert r == .ok
}

fn test_flag_module() {
	all := os.walk_ext(c_flag_module_root, '_test.TODO.w')
	mut files := []string{}
	for file in all {
		if file.contains('${os.path_separator}tests${os.path_separator}') {
			files << file
		}
	}
	assert files.len > 0

	results := util.spawn_jobs(files, c_num_workers, 'flag', fn (file string) string {
		run(file) or { return 'E${err.msg()}' }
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
		panic('[ERROR] The above tests failed')
	}
	assert true
}
