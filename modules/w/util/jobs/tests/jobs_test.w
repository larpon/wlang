$test {
	os: nix
}
$import os
$import w.exe
$import w.util.jobs

fn test_execute() {
	results := jobs.execute(['echo a', 'exit 3'], jobs: 2)
	assert results.len == 2
	assert results[0].exit_code == 0 && results[0].output == 'a\n'
	assert results[1].exit_code == 3
}

fn test_run_keeps_the_order_of_jobs() {
	all := []jobs.Job{}
	for i in 0..8 {
		all << jobs.Job{
			args: ['sh', '-c', 'sleep 0.0\$((\$W_JOBS_TEST_I % 3)); echo \$W_JOBS_TEST_I']
			env:  #{'W_JOBS_TEST_I': i.str()}
		}
	}
	all << jobs.Job{
		args: ['false']
	}
	for n in [0, 1, 4] {
		results := jobs.run(all, jobs: n)
		assert results.len == 9
		for i in 0..8 {
			assert results[i].exit_code == 0 && results[i].output == '${i}\n', results[i].output
		}
		assert results[8].exit_code == 1
	}
}

fn test_run_without_jobs() {
	assert jobs.run([]jobs.Job{}).len == 0
	assert jobs.execute([]string{}).len == 0
}

fn test_run_many_times() {
	for _ in 0..50 {
		results := jobs.run([jobs.Job{args: ['true']}, jobs.Job{args: ['echo', 'x']}], jobs: 8)
		assert results[0].exit_code == 0 && results[1].output == 'x\n'
	}
}

fn test_run_messages_and_verbose() {
	a := context.temp_allocator
	wlang := exe.w(allocator: a) or { panic(err.msg()) }
	program := os.join_path_single(os.w_tmp_dir(a), 'w_jobs_messages_${os.getpid()}.w'@(a), a)
	os.write_file(program, "\$import w.util.jobs\n\nfn main() {\n\tjobs.run([jobs.Job{args: ['echo', 'a b'], message: 'building x'}])\n}\n", a) or { panic(err.msg()) }
	defer {
		os.rm(program, a) or {}
	}
	res := os.run([wlang, 'run', program], env: #{'W_JOBS_VERBOSE': '1'})
	assert res.exit_code == 0, res.output
	assert res.output.contains('building x\n'), res.output
	assert res.output.contains("[INFO] running `echo 'a b'`"), res.output
}
