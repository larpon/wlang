$import os

fn main() {
	os.execvp('/nonexistent/w_execvp_test', ['a', 'b']) or {
		assert err.msg() == 'No such file or directory'
		println('execvp failed: ${err.msg()}')
		return
	}
	assert false, 'execvp returned without error'
}
