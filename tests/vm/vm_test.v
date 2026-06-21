// vtest vflags: -d exit_after_panic_message
import os
import runtime
import w
import w.vm
import w.code
import w.errors
import w.util

const c_tests_root_path = os.join_path(os.real_path(@DIR))

const c_num_workers = runtime.nr_cpus()

struct VMTestJob {
mut:
	file string
	err  string
}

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

fn run_cb(user_data voidptr) ! {
	mut job := unsafe { &VMTestJob(user_data) }
	run(job.file) or {
		job.err = err.msg()
		return
	}
	eprintln('[OK] ${job.file}')
}

// c_known_broken are `.w` files that do not run cleanly yet
const c_known_broken = [
	// Printing structs with identical names across modules (a local `Allocator` plus `mem.Allocator`):
	// generated `str()` maps wrongly between the structs
	'imported_module_struct_init_disambiguation.w',
]

fn test_vm() {
	files := os.walk_ext(c_tests_root_path, '.w').filter(os.base(it) !in c_known_broken)
	assert files.len > 0

	mut errs := []string{}
	$if gcboehm ? {
		mut test_jobs := []VMTestJob{cap: files.len}
		for file in files {
			test_jobs << VMTestJob{
				file: file
			}
		}
		mut jobs := []util.ShellJob{cap: test_jobs.len}
		for i in 0 .. test_jobs.len {
			jobs << util.ShellJob{
				callback:  run_cb
				user_data: unsafe { &test_jobs[i] }
			}
		}
		util.run_jobs(jobs) or { panic(err.msg()) }

		for tj in test_jobs {
			if tj.err != '' {
				errs << '[ERROR] ${tj.file}:\n${tj.err}'
			}
		}
	} $else {
		// NOTE: `-gc none` run each case in it's own forked process so the OS reclaims memory.
		// Currently (20260618) the V implementation of the compile/VM pipeline leaks enough memory with `-gc none` to make
		// running tests in parallel in the same process not feasible
		results := util.fork_jobs(files.len, c_num_workers, 'vm', fn [files] (i int) string {
			run(files[i]) or { return 'E${err.msg()}' }
			return 'O'
		})
		for i, r in results {
			if r == '' {
				errs << '[ERROR] ${files[i]}:\n<child produced no result (crashed?)>'
			} else if r.starts_with('E') {
				errs << '[ERROR] ${files[i]}:\n${r[1..]}'
			}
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
