$test {
	os: linux
}

$import term

libc :: $system_library 'libc'

fn c_pipe(fds &i32) int $foreign libc 'pipe'

fn c_dup(fd int) int $foreign libc 'dup'

fn c_dup2(oldfd int, newfd int) int $foreign libc 'dup2'

fn c_write(fd int, buf &void, count usize) isize $foreign libc 'write'

fn c_close(fd int) int $foreign libc 'close'

fn read_password_from_pipe(input string) !string {
	fds := [2]i32{}
	assert c_pipe(&fds[0]) == 0
	assert c_write(fds[1], input.str, usize(input.len)) == isize(input.len)
	c_close(fds[1])
	saved_stdin :: c_dup(0)
	c_dup2(fds[0], 0)
	c_close(fds[0])
	defer {
		c_dup2(saved_stdin, 0)
		c_close(saved_stdin)
	}
	return term.read_password('password: ', context.temp_allocator)
}

fn test_read_password_reads_piped_line() {
	line := read_password_from_pipe('secret\nnext\n') or { panic(err.msg()) }
	assert line == 'secret'
	crlf_line := read_password_from_pipe('pass word\r\n') or { panic(err.msg()) }
	assert crlf_line == 'pass word'
}

fn test_read_password_errors_on_empty_input() {
	read_password_from_pipe('') or {
		assert err.msg().contains('read_password')
		return
	}
	assert false
}
