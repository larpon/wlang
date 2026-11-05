$test {
	compare: false
}

$import os
$import time
$import w.exe

wexe := ''
tfolder := ''
test_os_process := ''
test_os_process_source := ''
echo_process_exe_filename := ''
echo_process_source_filename := ''
echo_process_source_code :: '
$import os

fn main() {
	for {
		line := os.get_line() or { exit(1) }
		println(line)
		eprintln(line)
	}
}
'

echo_wait_timeout :: 5 // seconds

fn testsuite_begin() {
	a :: context.@allocator
	wexe = exe.w(allocator: a) or { panic(err.msg()) }
	// NOTE: a folder per process, `wlang test` runs this file on the VM and the C backend at the same time
	tfolder = os.join_path(os.w_tmp_dir(a), 'os_process_tests_${os.getpid()}'@(a), a)
	test_os_process = os.join_path(tfolder, 'test_os_process.exe', a)
	test_os_process_source = os.join_path(@code.dir, 'testdata', 'test_os_process.w', a)
	echo_process_exe_filename = os.join_path(tfolder, 'echo.exe', a)
	echo_process_source_filename = os.join_path(tfolder, 'echo.w', a)
	os.rmdir_all(tfolder) or {}
	os.mkdir_all(tfolder) or { panic(err.msg()) }
	os.system('${os.quoted_path(wexe)} -b c -o ${os.quoted_path(test_os_process)} ${os.quoted_path(test_os_process_source)}'@temp)
	assert os.exists(test_os_process)

	os.write_file(echo_process_source_filename, echo_process_source_code) or { panic(err.msg()) }
	os.system('${os.quoted_path(wexe)} -b c -o ${os.quoted_path(echo_process_exe_filename)} ${os.quoted_path(echo_process_source_filename)}'@temp)
	assert os.exists(echo_process_exe_filename)
}

fn testsuite_end() {
	os.rmdir_all(tfolder) or {}
}

fn test_getpid() {
	eprintln(@code.fn)
	pid :: os.getpid()
	eprintln('current pid: ${pid}'@temp)
	assert pid != 0
}

fn test_set_work_folder() {
	eprintln(@code.fn)
	new_work_folder := os.real_path(os.temp_dir())
	parent_working_folder :: os.getwd()
	eprintln('[${@code.file}:${@code.line}] new_work_folder: ${new_work_folder}'@temp)
	eprintln('[${@code.file}:${@code.line}] parent_working_folder: ${parent_working_folder}'@temp)
	if new_work_folder == parent_working_folder {
		eprintln('... skipping ${@code.fn} because the working folder is the temporary one'@temp)
		return
	}
	p := os.new_process(test_os_process)
	p.set_args(['-show_wd', '-target', 'stdout'])
	p.set_work_folder(new_work_folder)
	p.set_redirect_stdio()
	p.wait()
	assert p.code == 0
	output := p.stdout_slurp().trim_space()
	p.close()
	$if @d.trace_process_output {
		eprintln('p output: "${output}"'@temp)
	}
	child_work_folder :: output.find_between('stdout, WORK_DIR=', '\n').trim_space()
	eprintln('[${@code.file}:${@code.line}] child_work_folder: ${child_work_folder}'@temp)
	assert child_work_folder == new_work_folder
	new_parent_work_folder :: os.getwd()
	eprintln('[${@code.file}:${@code.line}] new_parent_work_folder: ${new_parent_work_folder}'@temp)
	assert new_parent_work_folder == parent_working_folder
	assert new_parent_work_folder != child_work_folder
	p.free()
}

fn test_set_environment() {
	eprintln(@code.fn)
	p := os.new_process(test_os_process)
	p.set_args(['-show_env', '-target', 'stdout'])
	p.set_environment(#{
		'W_OS_TEST_PORT': '1234567890'
	})
	p.set_redirect_stdio()
	p.wait()
	assert p.code == 0
	output := p.stdout_slurp().trim_space()
	p.close()
	$if @d.trace_process_output {
		eprintln('p output: "${output}"'@temp)
	}
	assert output.contains('W_OS_TEST_PORT=1234567890'), output
	p.free()
}

fn test_run() {
	eprintln(@code.fn)
	p := os.new_process(test_os_process)
	p.set_args(['-timeout_ms', '150', '-period_ms', '50'])
	p.run()
	assert p.status == .running
	assert p.pid > 0
	assert p.pid != os.getpid()
	i := 0
	for {
		if !p.is_alive() {
			break
		}
		$if @d.trace_process_output {
			os.system('ps -opid= -oppid= -ouser= -onice= -of= -ovsz= -orss= -otime= -oargs= -p ${p.pid}'@temp)
		}
		time.sleep(50 * time.millisecond)
		i++
	}
	p.wait()
	assert p.code == 0
	assert p.status == .exited

	eprintln('polling iterations: ${i}'@temp)
	assert i < 50
	p.close()
	p.free()
}

fn test_wait() {
	eprintln(@code.fn)
	p := os.new_process(test_os_process)
	assert p.status != .exited
	p.wait()
	assert p.status == .exited
	assert p.code == 0
	assert p.pid != os.getpid()
	p.close()
	p.free()
}

fn test_slurping_output() {
	eprintln(@code.fn)
	p := os.new_process(test_os_process)
	p.set_args(['-timeout_ms', '600', '-period_ms', '50'])
	p.set_redirect_stdio()
	assert p.status != .exited
	p.wait()
	assert p.status == .exited
	assert p.code == 0
	output := p.stdout_slurp().trim_space()
	errors := p.stderr_slurp().trim_space()
	p.close()
	$if @d.trace_process_output {
		eprintln('---------------------------')
		eprintln('p output: "${output}"'@temp)
		eprintln('p errors: "${errors}"'@temp)
		eprintln('---------------------------')
	}
	assert output.contains('stdout, 1'), output
	assert output.contains('stdout, 2'), output
	assert output.contains('stdout, 3'), output
	assert output.contains('stdout, 4'), output
	assert errors.contains('stderr, 1'), errors
	assert errors.contains('stderr, 2'), errors
	assert errors.contains('stderr, 3'), errors
	assert errors.contains('stderr, 4'), errors
	p.free()
}

fn echo(p &os.Process, echo_string string) {
	// append `\n`, as `echo.exe` use `get_line()`
	p.stdin_write('${echo_string}\n'@temp)
	got_echo_back := false
	echo_back := ''
	timeout := 0
	for p.is_alive() && timeout < echo_wait_timeout * 1000 / 50 {
		if p.is_pending(.stdout) {
			echo_back = p.stdout_read()
			got_echo_back = true
			break
		}
		time.sleep(50 * time.millisecond)
		timeout++
	}
	assert got_echo_back
	assert echo_back.trim_space() == echo_string.trim_space()
}

fn test_stdin_write() {
	eprintln(@code.fn)
	p := os.new_process(echo_process_exe_filename)
	p.set_redirect_stdio()
	assert p.status != .exited
	p.run()
	echo(p, 'hello')
	echo(p, 'world')
	p.signal_kill()
	p.close()
	p.free()
}
