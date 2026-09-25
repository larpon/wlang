$import term.termios

fn test_portable() {
	assert 123 == termios.flag(123)
	o := termios.Termios{
		c_lflag: u32(termios.flag(0xFFFF))
	}
	n := o
	n.c_lflag = n.c_lflag & u32(termios.invert(1))
	assert n.c_lflag != o.c_lflag
	n.disable_echo()
	assert (n.c_lflag & u32(termios.c_echo)) == u32(0)
}

fn test_termios() {
	original_term := termios.Termios{}
	if termios.tcgetattr(0, &original_term) != 0 {
		// stdin is not a terminal
		return
	}
	silent_term := original_term
	silent_term.c_lflag = silent_term.c_lflag & u32(termios.invert(termios.c_echo))
	termios.tcsetattr(0, termios.c_tcsanow, &silent_term)

	check_term := termios.Termios{}
	termios.tcgetattr(0, &check_term)
	assert check_term.c_lflag == silent_term.c_lflag

	termios.tcsetattr(0, termios.c_tcsanow, &original_term)

	termios.tcgetattr(0, &check_term)
	assert check_term.c_lflag == original_term.c_lflag
}

fn main() {
	test_portable()
	test_termios()
}
