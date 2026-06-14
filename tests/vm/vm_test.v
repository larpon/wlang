// vtest vflags: -d exit_after_panic_message
import os
import w
import w.vm
import w.code
import w.errors
import w.util

const c_tests_root_path = os.join_path(os.real_path(@DIR))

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

fn test_vm() {
	files := os.walk_ext(c_tests_root_path, '.w')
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

	mut errs := []string{}
	for tj in test_jobs {
		if tj.err != '' {
			errs << '[ERROR] ${tj.file}:\n${tj.err}'
		}
	}
	assert files.len > 0
	if errs.len > 0 {
		for e in errs {
			eprintln(e)
		}
		panic('[ERROR] The above tests failed')
		// assert false
	}
	assert true
}
