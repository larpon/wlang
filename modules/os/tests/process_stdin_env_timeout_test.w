$import os

fn test_stdin_write_and_close() {
	$if @os.windows {
		return
	}
	p := os.new_process('/bin/cat')
	p.set_redirect_stdio()
	p.run()
	p.stdin_write('y\ny\n')
	p.close_stdin()
	output :: p.stdout_slurp(context.@allocator)
	p.wait()
	assert output == 'y\ny\n'
	assert p.code == 0
	p.close()
	p.free()
}

fn test_set_environment_variable() {
	$if @os.windows {
		return
	}
	os.setenv('W_TEST_PARENT_VAR', 'parent', true)
	p := os.new_process('/bin/sh')
	p.set_args(['-c', 'printf "%s:%s:%s" "$W_TEST_CHILD_VAR" "$W_TEST_PARENT_VAR" "$W_TEST_OTHER_VAR"'])
	p.set_environment_variable('W_TEST_CHILD_VAR', 'first')
	p.set_environment_variable('W_TEST_PARENT_VAR', 'child')
	p.set_environment_variable('W_TEST_CHILD_VAR', 'second')
	p.set_redirect_stdio()
	p.run()
	output :: p.stdout_slurp(context.@allocator)
	p.wait()
	assert output == 'second:child:'
	p.close()
	p.free()
	// test set_environment does not inherit any env vars from the parent process
	q := os.new_process('/bin/sh')
	q.set_args(['-c', 'printf "%s:%s:%s" "$W_TEST_CHILD_VAR" "$W_TEST_PARENT_VAR" "$W_TEST_OTHER_VAR"'])
	q.set_environment(#{
		'W_TEST_OTHER_VAR': 'other'
	})
	q.set_environment_variable('W_TEST_CHILD_VAR', 'added')
	q.set_redirect_stdio()
	q.run()
	output_custom :: q.stdout_slurp(context.@allocator)
	q.wait()
	assert output_custom == 'added::other'
	q.close()
	q.free()
	os.unsetenv('W_TEST_PARENT_VAR')
}

fn test_wait_timeout() {
	$if @os.windows {
		return
	}
	p := os.new_process('/bin/sh')
	p.set_args(['-c', 'sleep 5'])
	p.run()
	assert !p.wait_timeout(50)
	assert p.is_alive()
	p.signal_kill()
	p.wait()
	p.close()
	p.free()
	q := os.new_process('/bin/sh')
	q.set_args(['-c', 'exit 3'])
	assert q.wait_timeout(5000)
	assert q.status == .exited
	assert q.code == 3
	q.close()
	q.free()
}

fn test_windows_command_line() ! {
	a :: context.@allocator
	plain :: os.windows_command_line('C:\\p\\a.exe', ['a', 'b c', '', 'x"y', 'tr ail\\', 'q\\"', 'tab\there'], a)!
	assert plain == '"C:\\p\\a.exe" a "b c" "" x\\"y "tr ail\\\\" q\\\\\\" "tab\there"'
	batch :: os.windows_command_line('C:\\t\\x.BAT', [
		'a', 'b c',
		'', 'x"y',
		'%PATH%', 'trail\\',
		'a&b', 'C:\\dir\\f.txt',
		'!x!', 'a^b|c',
	], a)!
	assert batch == 'cmd.exe /e:ON /v:OFF /d /c ""C:\\t\\x.BAT" a "b c" "" "x""y" "%%cd:~,%PATH%%cd:~,%" "trail\\\\" "a&b" C:\\dir\\f.txt "!x!" "a^b|c""'
	cmd :: os.windows_command_line('tool.cmd', ['--licenses'], a)!
	assert cmd == 'cmd.exe /e:ON /v:OFF /d /c ""tool.cmd" --licenses"'
	os.windows_command_line('x.bat', ['a\nb'], a) or {
		assert err.msg().contains('line break')
		return
	}
	assert false, 'break in a batch argument should fail'
}

fn test_windows_command_line_bad_program() {
	os.windows_command_line('C:\\dir\\', []string{}, context.@allocator) or { return }
	assert false, 'path ending in a backslash should fail'
}
