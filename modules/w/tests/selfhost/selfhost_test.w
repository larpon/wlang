$test {
	backends: c
}

$import os
$import runtime
$import w.build

// NOTE: these files are NOT part of `cmd_wlang_c_vs_vm_test.w`

c_want_marker :: '@@want '

struct FileJob {
	file string
	ww   string
	work string
	root string
}

struct FileResult {
	file string
	err  string
}

fn run_file(job FileJob) FileResult {
	a :: context.temp_allocator
	bin := os.join_path(job.work, os.file_name(job.file, a).all_before_last('.', a), a)

	build_res :: os.execute('cd ${os.quoted_path(job.root, a)} && ${os.quoted_path(job.ww, a)} -b c -o ${os.quoted_path(bin, a)} ${os.quoted_path(job.file, a)}'@(a), a)
	if build_res.exit_code != 0 {
		return FileResult{
			file: job.file
			err:  'build failed (exit ${build_res.exit_code}):\n${build_res.output}'@(a)
		}
	}
	res :: os.execute('cd ${os.quoted_path(job.root, a)} && ${os.quoted_path(bin, a)}'@(a), a)
	if res.exit_code != 0 {
		return FileResult{
			file: job.file
			err:  'exit ${res.exit_code}:\n${res.output}'@(a)
		}
	}
	return FileResult{
		file: job.file
		err:  check_expects(res.output)
	}
}

fn check_expects(output string) string {
	a :: context.temp_allocator
	got := []string{@allocator: a}
	for _, line in output.split_into_lines(a) {
		if line.starts_with(c_want_marker) {
			want :: line.all_after(c_want_marker, a)
			have :: got.join('|', a)
			if have != want {
				return 'output differs:\ngot:  ${have}\nwant: ${want}\n--- output ---\n${output}'@(a)
			}
			got.clear()
			continue
		}
		got << line
	}
	return ''
}

fn file_worker(jobs_ch chan FileJob, results_ch chan FileResult) {
	for {
		job := <-jobs_ch or { break }
		results_ch <- run_file(job)
	}
}

fn test_selfhost() {
	a :: context.temp_allocator
	if os.execute('tcc -v', a).exit_code != 0 && os.execute('cc --version', a).exit_code != 0 {
		assert false, 'no C compiler (tcc/cc) found'
		return
	}
	root :: os.real_path(os.dir(@w.modules, a), a)
	work := os.join_path(os.w_tmp_dir(a), 'w_selfhost_test_${os.getpid()}'@(a), a)
	os.mkdir_all(work, allocator: a) or { panic(err.msg()) }
	defer {
		os.rmdir_all(work, a) or {}
	}
	ww :: build.w(name: 'w_selfhost_test', allocator: a) or {
		panic('building `ww` (cmd/wlang.w) failed:\n${err.msg()}')
	}

	files := []string{@allocator: a}
	// NOTE: `_test.w` files are test runners like this one, not selfhost programs
	for _, file in os.walk_ext(os.real_path(@code.dir, a), '.w', allocator: a) {
		if !file.ends_with('_test.w') {
			files << file
		}
	}
	files.sort()
	assert files.len > 0

	jobs_ch := chan FileJob{cap: files.len + 1}
	results_ch := chan FileResult{cap: files.len + 1}
	num_cpus :: runtime.nr_cpus()
	num_workers :: if files.len < num_cpus { files.len } else { num_cpus }
	threads := []thread{}
	for _ in 0..num_workers {
		threads << spawn file_worker(jobs_ch, results_ch)
	}
	for _, file in files {
		jobs_ch <- FileJob{
			file: file
			ww:   ww
			work: work
			root: root
		}
	}
	jobs_ch.close()
	errs := []string{@allocator: a}
	for _ in 0..files.len {
		res :: <-results_ch
		if res.err != '' {
			errs << '[ERROR] ${res.file}:\n${res.err}'@(a)
		}
	}
	threads.wait()

	for _, e in errs {
		eprintln(e)
	}
	assert errs.len == 0, '${errs.len} of ${files.len} selfhost test(s) failed (see above)'
}
