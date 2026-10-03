// vtest vflags: -d exit_after_panic_message
import os
import runtime
import w
import w.vm
import w.code
import w.errors
import w.util

const c_tests_root_path = os.real_path(os.join_path(@VMODROOT, 'tests', 'common'))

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

fn test_vm() {
	// NOTE: `_test.w` files run with `wlang test`
	files := os.walk_ext(c_tests_root_path, '.w').filter(!it.ends_with('_test.w'))
	assert files.len > 0

	// NOTE: each file runs in its own child process so the OS reclaims its memory at exit
	results := util.spawn_jobs(files, c_num_workers, 'vm', fn (file string) string {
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
		// assert false
	}
	assert true
}
