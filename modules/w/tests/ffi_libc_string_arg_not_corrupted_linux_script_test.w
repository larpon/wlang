$test {
	os: linux
}

libc :: $system_library 'libc'

fn strlen(s &char) usize $foreign libc
fn atoi(s &char) int $foreign libc

fn strlen_of_w_string() usize {
	s :: 'abcdefghij'
	return strlen(s.str)
}

assert strlen_of_w_string() == 10

fn strlen_twice() usize {
	s :: 'abcdefghij'
	strlen(s.str)
	return strlen(s.str)
}

assert strlen_twice() == 10

fn atoi_of_w_string() int {
	s :: '98765'
	return atoi(s.str)
}

assert atoi_of_w_string() == 98765
