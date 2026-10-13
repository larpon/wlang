import os
import runtime

// NOTE: these files are NOT part of `cmd_wlang_w_c_vs_vm_test.v`

const c_tests_root_path = os.real_path(@DIR)

const c_project_root = os.real_path(@VMODROOT)

const c_num_workers = runtime.nr_cpus()

struct FileJob {
	file string
	vw   string
	work string
}

struct FileResult {
	file string
	err  string
}

fn run_file(job FileJob) FileResult {
	bin := os.join_path(job.work, os.file_name(job.file).all_before_last('.'))

	build := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(job.vw)} -b c -o ${os.quoted_path(bin)} ${os.quoted_path(job.file)}')
	if build.exit_code != 0 {
		return FileResult{job.file, 'build failed (exit ${build.exit_code}):\n${build.output}'}
	}
	res := os.execute('cd ${os.quoted_path(c_project_root)} && ${os.quoted_path(bin)}')
	if res.exit_code != 0 {
		return FileResult{job.file, 'exit ${res.exit_code}:\n${res.output}'}
	}
	return FileResult{job.file, check_expects(res.output)}
}

fn check_expects(output string) string {
	mut got := []string{}
	for line in output.split_into_lines() {
		if line.starts_with(c_want_marker) {
			want := line.all_after(c_want_marker)
			have := got.join('|')
			if have != want {
				return 'output differs:\ngot:  ${have}\nwant: ${want}\n--- output ---\n${output}'
			}
			got.clear()
			continue
		}
		got << line
	}
	return ''
}

const c_want_marker = '@@want '

fn file_worker(jobs_ch chan FileJob, results_ch chan FileResult) {
	for {
		job := <-jobs_ch or { break }
		results_ch <- run_file(job)
	}
}

fn test_selfhost() {
	if os.execute('tcc -v').exit_code != 0 && os.execute('cc --version').exit_code != 0 {
		eprintln('[${@FN}] no C compiler (tcc/cc) found - skipping')
		return
	}
	work := os.join_path(os.vtmp_dir(), 'w_selfhost_test_${os.getpid()}')
	os.mkdir_all(work) or { panic(err) }
	defer {
		os.rmdir_all(work) or {}
	}
	vw := os.join_path(work, 'vw')
	res_v := os.execute('${os.quoted_path(@VEXE)} -gc boehm ${os.quoted_path(os.join_path(c_project_root,
		'cmd', 'wlang.v'))} -o ${os.quoted_path(vw)}')
	assert res_v.exit_code == 0, 'building `vw` (v -gc boehm cmd/wlang.v) failed:\n${res_v.output}'

	mut files := os.walk_ext(c_tests_root_path, '.w')
	files.sort()
	assert files.len > 0

	jobs_ch := chan FileJob{cap: files.len + 1}
	results_ch := chan FileResult{cap: files.len + 1}
	num_workers := if files.len < c_num_workers { files.len } else { c_num_workers }
	mut threads := []thread{}
	for _ in 0 .. num_workers {
		threads << spawn file_worker(jobs_ch, results_ch)
	}
	for file in files {
		jobs_ch <- FileJob{file, vw, work}
	}
	jobs_ch.close()
	mut errs := []string{}
	for _ in 0 .. files.len {
		res := <-results_ch
		if res.err != '' {
			errs << '[ERROR] ${res.file}:\n${res.err}'
		}
	}
	threads.wait()

	for e in errs {
		eprintln(e)
	}
	assert errs.len == 0, '${errs.len} of ${files.len} selfhost test(s) failed (see above)'
}
