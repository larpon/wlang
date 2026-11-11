$test {
	backends: c, jit // TODO: too slow for the VM
	compare: false // output has addresses
}

$import os
$import mem
$import runtime
$import w
$import w.test.runner
$import w.exe

struct Job {
	tf      runner.TestFile
	backend string
}

struct Session {
	jobs    []Job
	results []runner.JobResult
	wlang   string
	w_flags string
}

fn worker(s &Session, todo chan int, done chan int) {
	for {
		i :: <-todo or { -1 }
		if i < 0 {
			break
		}
		job := s.jobs[i]
		a := mem.default_allocator()
		cmd := runner.command(s.wlang, s.w_flags, &job.tf, job.backend, a)
		// eprintln('[INFO] running ${cmd}'@temp)
		s.results[i] = runner.run(cmd, 0, a)
		done <- i
	}
}

// test_common runs every `tests/common` W file that is NOT a `_test.w` file on both VM and C backends.
// (`_test.w` is already tested with `wlang test`)
fn test_common() {
	arena := mem.make_arena(grow: true)
	defer {
		arena.free()
	}
	a := arena.allocator()
	s := Session{
		jobs:    []Job{@allocator: a}
		wlang:   exe.w(allocator: a) or { panic(err.msg()) }
		w_flags: os.getenv('W_TEST_WFLAGS', a) or { ''.clone(a) }
	}
	for file in os.walk_ext(@code.dir, '.w', allocator: a) {
		if file.ends_with(runner.c_test_file_suffix) {
			continue
		}
		for backend in w.c_supported_backends {
			s.jobs << Job{
				tf:      runner.TestFile{
					// TODO: `wlang fmt` is odd with `tf:       ...` above??
					path: file
				}
				backend: backend
			}
		}
	}
	assert s.jobs.len > 0
	s.results = []runner.JobResult{len: s.jobs.len, @allocator: a}

	todo := chan int{cap: s.jobs.len}
	done := chan int{cap: s.jobs.len}
	for i in 0..s.jobs.len {
		todo <- i
	}
	todo.close()
	for _ in 0..runtime.w_jobs() {
		spawn worker(&s, todo, done)
	}
	for _ in 0..s.jobs.len {
		_ = <-done // TODO: `wlang fmt` is not like above??
	}

	failed := 0
	for r in s.results {
		if r.ok {
			println('[OK] ${r.cmd}:\n${r.output}'@(a))
		} else {
			eprintln('[ERROR] ${r.cmd}:\n${r.output}'@(a))
			failed++
		}
	}
	assert failed == 0
}
